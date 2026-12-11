// `ReadReachRuleTests` — a deny rule of a person about a folder stops each
// read that reaches a file of that folder, also a read whose arguments name no
// file of it (card ^x8gjq51): a search of the session folder, the text of a
// listed file, the diffs, the git reads, the snapshots and a patch.
//
// A result that depends on the content of a file reaches the file: a text, a
// count, a total, a hit or a miss, and the list of the changed files.
//
// Each case has a real repository with one file in the denied folder and one
// open file, each with a mark that no path holds.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsHooks
import Synchronization
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for a folder rule on each read of file content.
@Suite("ReadReachRuleTests", .ownsTemporaryDirectories)
struct ReadReachRuleTests {

    /// The denied folder, relative to the work folder.
    static let secretsFolder = "secrets"

    /// The file in the denied folder.
    static let secretFile = "\(secretsFolder)/key.txt"

    /// The folder that no rule denies.
    static let openFolder = "docs"

    /// The file that no rule denies.
    static let openFile = "\(openFolder)/plain.txt"

    /// The text that each version of the denied file holds.
    static let secretMark = "hidden-value"

    /// The text that each version of the open file holds.
    static let openMark = "plain-value"

    /// The name of each temporary folder of a test.
    private static let testDirectoryName = "ReadReachRuleTests"

    /// The session key of the snapshots of a case.
    private static let sessionKey = "read-reach"

    /// A repository with commits of the two files, and a new version of one or
    /// of each file in the work folder.
    struct Fixture {
        /// The repository. It removes its folder when it goes.
        let repository: TemporaryGitRepository

        /// Makes the repository: two commits of each file, then a third
        /// version in the work folder. With no change of the secret, the last
        /// commit and the work folder change only the open file.
        ///
        /// - Parameter changingSecret: Whether the second commit and the work
        ///   folder change the file in the denied folder. The default is
        ///   `true`.
        /// - Throws: An error when a write or a commit fails.
        init(changingSecret: Bool = true) throws {
            repository = try TemporaryGitRepository()
            let write = { (version: String, repository: TemporaryGitRepository, isFirst: Bool) in
                if isFirst || changingSecret {
                    try repository.write("\(ReadReachRuleTests.secretMark) \(version)\n", to: secretFile)
                }
                try repository.write("\(ReadReachRuleTests.openMark) \(version)\n", to: openFile)
            }
            try write("one", repository, true)
            try repository.commit(message: "one")
            try write("two", repository, false)
            try repository.commit(message: "two")
            try write("three", repository, false)
        }

        /// The work folder.
        var root: URL { repository.workDirectory }

        /// The rule that denies each read in a folder of the work folder.
        ///
        /// - Parameter folder: The folder, relative to the work folder.
        /// - Returns: The rule, with each spelling of the folder.
        func rule(on folder: String) -> PersonRule {
            let url = root.appendingPathComponent(folder, isDirectory: true)
            let given = url.path(percentEncoded: false)
            let resolved = url.resolvingSymlinksInPath().path(percentEncoded: false)
            return PersonRule(actions: [.read], folders: [given, resolved, "/private" + resolved])
        }

        /// Makes the builder of a registry with the files and the git
        /// capability of the work folder.
        ///
        /// - Returns: The builder.
        /// - Throws: An error of a capability.
        func builder() throws -> MultiTool.Builder {
            try MultiTool.Builder(mode: .open)
                .withFiles(root: root, deniedPaths: .none, folderWatch: .testProcessWatcher)
                .withGit(root: root, deniedPaths: .none)
        }

        /// Runs one document with the model tool `graphql` under a rule that
        /// is the field check of the host.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - rule: The rule.
        /// - Returns: The response as JSON text.
        /// - Throws: An error of the build or of the call.
        func graphQL(_ document: String, under rule: PersonRule) async throws -> String {
            let registry = try builder().withGraphQLFieldChecks([rule.fieldCheck]).buildRegistry()
            return try await Self.call(document, of: registry)
        }

        /// Runs one document with the model tool `graphql` of a registry.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - registry: The registry.
        /// - Returns: The response as JSON text.
        /// - Throws: An error of the mount or of the call.
        static func call(_ document: String, of registry: MultiTool.Registry) async throws -> String {
            let tool = try #require(
                try registry.makeSessionTools(selection: nil).compactMap { $0 as? UnifiedGraphQLTool }.first)
            return try await asRootModel { try await tool.call(arguments: GraphQLArguments(query: document)) }
        }

        /// Runs one call in a snippet under a rule that is the inner-call
        /// check of the host.
        ///
        /// - Parameters:
        ///   - call: The call in the snippet, for example `tools.files.search({ pattern: "." })`.
        ///   - rule: The rule.
        /// - Returns: The output of the snippet: the result as JSON, or the
        ///   text of the error.
        /// - Throws: An error of the build or of the snippet.
        func snippet(_ call: String, under rule: PersonRule) async throws -> String {
            let tool = MultiTool(registry: try builder().withInnerCallCheck(rule.check).buildRegistry())
            // In a session, as a run of a model: a group of the session folder needs one.
            return try await asRootModel {
                try await tool.call(
                    arguments: RunCodeArguments(
                        code: "try { return JSON.stringify(await \(call)); } catch (error) { return String(error); }"))
            }
        }
    }

    /// The documents that read the content of the files, or depend on it, and
    /// whose arguments name no file of the denied folder.
    static let documents = [
        #"{ files { grep(pattern: ".") { matches { file text } } } }"#,
        #"{ files { list(filter: "under:secrets") { items { text } } } }"#,
        #"{ files { diffs { path diff } } }"#,
        #"{ files { diffs { path } } }"#,
        #"{ files { grep(pattern: "hidden", outputMode: "count") { matchCount } } }"#,
        #"{ files { grep(pattern: "hidden", outputMode: "filesWithMatches") { files } } }"#,
        #"{ files { search(query: "hidden") { total } } }"#,
        #"{ search(query: "hidden") { sections { noun rows { snippet } error { code } } } }"#,
        #"{ git { status { files { items { path diff } } } } }"#,
        #"{ git { status { isClean } } }"#,
        #"{ git { commit(ref: "HEAD") { diff } } }"#,
        #"{ git { commit(ref: "HEAD") { files { items { path additions } } } } }"#,
        #"{ git { diff { changes { items { afterContent } } } } }"#,
        #"{ git { changes(range: "HEAD~1..HEAD") { files { items { path } } } } }"#,
    ]

    /// The calls of a snippet that read the content of the files, or depend
    /// on it, and whose arguments name no file of the denied folder. Git has
    /// no verb of its own: a snippet reads it with `tools.graphql`.
    static let snippetCalls = [
        #"tools.files.search({ pattern: "." })"#,
        #"tools.files.search({ pattern: "hidden", outputMode: "count" })"#,
        #"tools.graphql("{ git { status { isClean } } }")"#,
        #"tools.graphql("{ git { diff { changes { items { afterContent } } } } }")"#,
        #"tools.graphql("{ git { commit(ref: \"HEAD\") { diff } } }")"#,
        #"tools.graphql("{ git { changes(range: \"HEAD~1..HEAD\") { files { items { path } } } } }")"#,
        #"tools.graphql("{ files { grep(pattern: \".\") { matches { text } } } }")"#,
    ]

    @Test("a folder rule denies each document that reaches a file of the folder", arguments: documents)
    func aFolderRuleDeniesTheDocument(_ document: String) async throws {
        let fixture = try Fixture()

        let response = try await fixture.graphQL(document, under: fixture.rule(on: Self.secretsFolder))

        #expect(response.contains(PersonRule.deniedCode), "response: \(response)")
        #expect(!response.contains(Self.secretMark), "response: \(response)")
    }

    @Test("a rule on a folder that the document does not reach lets it run", arguments: documents)
    func aRuleOnAnotherFolderLetsTheDocumentRun(_ document: String) async throws {
        let fixture = try Fixture()

        let response = try await fixture.graphQL(document, under: fixture.rule(on: "elsewhere"))

        #expect(!response.contains("\"errors\""), "response: \(response)")
    }

    @Test("a folder rule denies each call of a snippet that reaches a file of the folder", arguments: snippetCalls)
    func aFolderRuleDeniesTheSnippetCall(_ call: String) async throws {
        let fixture = try Fixture()

        let output = try await fixture.snippet(call, under: fixture.rule(on: Self.secretsFolder))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
        #expect(!output.contains(Self.secretMark), "output: \(output)")
    }

    @Test("a rule on a folder that the call does not reach lets it run", arguments: snippetCalls)
    func aRuleOnAnotherFolderLetsTheSnippetCallRun(_ call: String) async throws {
        let fixture = try Fixture()

        let output = try await fixture.snippet(call, under: fixture.rule(on: "elsewhere"))

        #expect(!output.contains(PersonRule.deniedCode), "output: \(output)")
        #expect(!output.contains("Error"), "output: \(output)")
    }

    @Test("a search that reaches no file of the folder runs under the rule")
    func aSearchOfAnOpenFolderRuns() async throws {
        let fixture = try Fixture()

        let response = try await fixture.graphQL(
            #"{ files { grep(pattern: ".", path: "docs") { matches { text } } } }"#,
            under: fixture.rule(on: Self.secretsFolder))

        #expect(response.contains(Self.openMark), "response: \(response)")
    }

    @Test("a folder rule stops a patch of a file in the folder before it writes")
    func aFolderRuleStopsThePatch() async throws {
        let fixture = try Fixture()
        let path = fixture.root.appendingPathComponent(Self.secretFile).path(percentEncoded: false)
        let patch = "*** Begin Patch\\n*** Delete File: \(path)\\n*** End Patch"

        let output = try await fixture.snippet(
            "tools.files.edit({ patch: \"\(patch)\" })", under: fixture.rule(on: Self.secretsFolder))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
        #expect(FileManager.default.fileExists(atPath: path))
    }

    @Test("a host with only the inner-call check is asked about the files that the graphql tool reaches")
    func theInnerCallCheckAloneStopsTheGraphQLTool() async throws {
        let fixture = try Fixture()
        let registry = try fixture.builder()
            .withInnerCallCheck(fixture.rule(on: Self.secretsFolder).check)
            .buildRegistry()

        let response = try await Fixture.call(Self.documents[0], of: registry)

        #expect(response.contains(PersonRule.deniedCode), "response: \(response)")
        #expect(!response.contains(Self.secretMark), "response: \(response)")
    }

    /// The documents whose result tells whether a file of the denied folder
    /// changed, also when it did not.
    static let changeDocuments = [
        #"{ git { status { isClean } } }"#,
        #"{ files { diffs { path } } }"#,
        #"{ git { commit(ref: "HEAD") { files { total } } } }"#,
        #"{ git { commit(ref: "HEAD") { diff } } }"#,
        #"{ git { changes(range: "HEAD~1..HEAD") { files { items { path } } } } }"#,
    ]

    @Test(
        "a folder rule denies a read of the changes also when no file of the folder changed",
        arguments: changeDocuments)
    func theRefusalDoesNotTellWhetherTheFileChanged(_ document: String) async throws {
        let fixture = try Fixture(changingSecret: false)

        let response = try await fixture.graphQL(document, under: fixture.rule(on: Self.secretsFolder))

        #expect(response.contains(PersonRule.deniedCode), "response: \(response)")
    }

    @Test("a folder rule denies the diffs that read a file of the folder through a link")
    func aFolderRuleDeniesTheDiffThroughALink() async throws {
        let fixture = try Fixture(changingSecret: false)
        // Git does not list the target, so only the link names it.
        let folder = "private"
        try fixture.repository.write("\(folder)/\n", to: ".gitignore")
        try fixture.repository.write("\(Self.secretMark) token\n", to: "\(folder)/token")
        try FileManager.default.createSymbolicLink(
            atPath: fixture.root.appendingPathComponent("\(Self.openFolder)/link").path(percentEncoded: false),
            withDestinationPath: "../\(folder)/token")

        let response = try await fixture.graphQL("{ files { diffs { path diff } } }", under: fixture.rule(on: folder))

        #expect(response.contains(PersonRule.deniedCode), "response: \(response)")
        #expect(!response.contains(Self.secretMark), "response: \(response)")
    }

    @Test("a folder rule denies the size of a listed file of the folder")
    func aFolderRuleDeniesTheSize() async throws {
        let fixture = try Fixture()

        let response = try await fixture.graphQL(
            #"{ files { list(filter: "under:secrets") { items { path size } } } }"#,
            under: fixture.rule(on: Self.secretsFolder))

        #expect(response.contains(PersonRule.deniedCode), "response: \(response)")
    }

    @Test("a rule on a folder lets the diff of a file outside it run")
    func theDiffOfAnOpenFileRuns() async throws {
        let fixture = try Fixture()

        let response = try await fixture.graphQL(
            #"{ files { diff(path: "docs/plain.txt") { diff } } }"#, under: fixture.rule(on: Self.secretsFolder))

        #expect(response.contains(Self.openMark), "response: \(response)")
    }

    /// A snapshot store with an open session on the work folder of a fixture.
    struct Snapshots {
        /// The store.
        let store = SnapshotStore(
            directory: TestSupport.makeTemporaryDirectory(named: ReadReachRuleTests.testDirectoryName))

        /// The session that a test binds for a call.
        let session: HookSession

        /// The fixture.
        let fixture: Fixture

        /// Opens the session on the work folder.
        ///
        /// - Parameter fixture: The fixture.
        /// - Throws: An error of the store.
        init(on fixture: Fixture) async throws {
            self.fixture = fixture
            session = HookSession(
                sessionID: "session-\(ReadReachRuleTests.sessionKey)", sessionKey: ReadReachRuleTests.sessionKey,
                parentSessionID: nil, workingDirectory: fixture.root,
                dataDirectory: TestSupport.makeTemporaryDirectory(named: ReadReachRuleTests.testDirectoryName))
            try await store.open(
                sessionKey: ReadReachRuleTests.sessionKey, owner: session.sessionID, workingDirectory: fixture.root)
        }

        /// Writes a new version of the secret and takes a checkpoint of it.
        ///
        /// - Throws: An error of the write or of the store.
        func takeAChangeOfTheSecret() async throws {
            try fixture.repository.write("\(ReadReachRuleTests.secretMark) four\n", to: ReadReachRuleTests.secretFile)
            _ = try await store.take(
                sessionKey: ReadReachRuleTests.sessionKey, owner: session.sessionID, trigger: .manual(label: nil))
        }

        /// The number of checkpoints of the session.
        ///
        /// - Returns: The number.
        /// - Throws: An error of the store.
        func checkpointCount() async throws -> Int {
            try await store.timelineCheckpoints(sessionKey: ReadReachRuleTests.sessionKey).count
        }

        /// Runs one call in a snippet of the session under a rule on the
        /// denied folder.
        ///
        /// - Parameter call: The call.
        /// - Returns: The output.
        /// - Throws: An error of the build or of the snippet.
        func snippet(_ call: String) async throws -> String {
            let registry = try MultiTool.Builder(mode: .open)
                .withCapability(SnapshotsCapability(store: store, sessionKey: { _ in ReadReachRuleTests.sessionKey }))
                .withInnerCallCheck(fixture.rule(on: ReadReachRuleTests.secretsFolder).check)
                .buildRegistry()
            // In a session, as a run of a model: a mutation of a group needs one.
            return try await asRootModel {
                try await HookSession.$current.withValue(session) {
                    try await MultiTool(registry: registry)
                        .call(
                            arguments: RunCodeArguments(
                                code: "try { return JSON.stringify(await \(call)); } "
                                    + "catch (error) { return String(error); }"))
                }
            }
        }

        /// Runs one document of the group `snapshots` under a rule on the
        /// denied folder.
        ///
        /// - Parameter document: The document.
        /// - Returns: The response.
        /// - Throws: An error of the build or of the call.
        func graphQL(_ document: String) async throws -> String {
            let registry = try MultiTool.Builder(mode: .open)
                .withCapability(SnapshotsCapability(store: store, sessionKey: { _ in ReadReachRuleTests.sessionKey }))
                .withGraphQLFieldChecks([fixture.rule(on: ReadReachRuleTests.secretsFolder).fieldCheck])
                .buildRegistry()
            return try await Fixture.call(document, of: registry)
        }

        /// The document that reads some fields of the first checkpoint.
        ///
        /// - Parameter fields: The fields.
        /// - Returns: The document.
        func showFirst(_ fields: String) -> String {
            "{ snapshots { show(id: \"\(session.sessionID):1\") { \(fields) } } }"
        }
    }

    /// The calls of the snapshots, whose results name the files that changed.
    /// The list is a field of the group, not a verb.
    static let snapshotCalls = [
        "tools.snapshots.take({})",
        #"tools.graphql("{ snapshots { list(sessionId: \"session-read-reach\") { items { files } } } }")"#,
    ]

    @Test("a folder rule denies a snapshot call that names a changed file of the folder", arguments: snapshotCalls)
    func aFolderRuleDeniesTheSnapshotCall(_ call: String) async throws {
        let snapshots = try await Snapshots(on: try Fixture())
        try await snapshots.takeAChangeOfTheSecret()

        let output = try await snapshots.snippet(call)

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }

    @Test("a denied take of a snapshot takes none")
    func aDeniedTakeTakesNoSnapshot() async throws {
        let snapshots = try await Snapshots(on: try Fixture())
        try snapshots.fixture.repository.write("\(Self.secretMark) four\n", to: Self.secretFile)

        let output = try await snapshots.snippet("tools.snapshots.take({})")

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
        #expect(try await snapshots.checkpointCount() == 0)
    }

    @Test("a denied rollback changes no file")
    func aDeniedRollbackChangesNoFile() async throws {
        let snapshots = try await Snapshots(on: try Fixture())
        try await snapshots.takeAChangeOfTheSecret()

        let output = try await snapshots.snippet(
            #"tools.graphql("mutation { snapshots { rollbackSnapshot(input: { id: \"session-read-reach:0\" }) "#
                + #"{ index } } }")"#)

        let secret = snapshots.fixture.root.appendingPathComponent(Self.secretFile)
        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
        #expect(try String(contentsOf: secret, encoding: .utf8) == "\(Self.secretMark) four\n")
    }

    @Test("a folder rule denies the files of a snapshot")
    func aFolderRuleDeniesTheFilesOfASnapshot() async throws {
        let snapshots = try await Snapshots(on: try Fixture())
        try await snapshots.takeAChangeOfTheSecret()

        let response = try await snapshots.graphQL(snapshots.showFirst("files"))

        #expect(response.contains(PersonRule.deniedCode), "response: \(response)")
    }

    @Test("a rule on a folder lets a read of a snapshot that names no file run")
    func theIndexOfASnapshotRuns() async throws {
        let snapshots = try await Snapshots(on: try Fixture())
        try await snapshots.takeAChangeOfTheSecret()

        let response = try await snapshots.graphQL(snapshots.showFirst("index"))

        #expect(response.contains(#""index":1"#), "response: \(response)")
    }
}
