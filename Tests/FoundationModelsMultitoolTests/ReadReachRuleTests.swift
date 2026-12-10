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

    /// A repository with one commit of the two files, and a new version of
    /// each file in the work folder.
    struct Fixture {
        /// The repository. It removes its folder when it goes.
        let repository: TemporaryGitRepository

        /// Makes the repository.
        ///
        /// - Throws: An error when a write or a commit fails.
        init() throws {
            repository = try TemporaryGitRepository()
            for version in ["one", "two"] {
                try repository.write("\(ReadReachRuleTests.secretMark) \(version)\n", to: secretFile)
                try repository.write("\(ReadReachRuleTests.openMark) \(version)\n", to: openFile)
                try repository.commit(message: version)
            }
            try repository.write("\(ReadReachRuleTests.secretMark) three\n", to: secretFile)
            try repository.write("\(ReadReachRuleTests.openMark) three\n", to: openFile)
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

        /// The builder of a registry with the files and the git capability of
        /// the work folder.
        var builder: MultiTool.Builder {
            MultiTool.Builder(mode: .open)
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
            let registry = try builder.withGraphQLFieldChecks([rule.fieldCheck]).buildRegistry()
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
        ///   - call: The call in the snippet, for example `tools.files.grep({ pattern: "." })`.
        ///   - rule: The rule.
        /// - Returns: The output of the snippet: the result as JSON, or the
        ///   text of the error.
        /// - Throws: An error of the build or of the snippet.
        func snippet(_ call: String, under rule: PersonRule) async throws -> String {
            let tool = MultiTool(registry: try builder.withInnerCallCheck(rule.check).buildRegistry())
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
    /// on it, and whose arguments name no file of the denied folder.
    static let snippetCalls = [
        #"tools.files.grep({ pattern: "." })"#,
        #"tools.files.grep({ pattern: "hidden", outputMode: "count" })"#,
        #"tools.git.status({})"#,
        #"tools.git.diff({})"#,
        #"tools.git.show({})"#,
        #"tools.git.commit({})"#,
        #"tools.git.changes({ range: "HEAD~1..HEAD" })"#,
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
            "tools.files.patch({ patch: \"\(patch)\" })", under: fixture.rule(on: Self.secretsFolder))

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
        #expect(FileManager.default.fileExists(atPath: path))
    }

    @Test("a host with only the inner-call check is asked about the files that the graphql tool reaches")
    func theInnerCallCheckAloneStopsTheGraphQLTool() async throws {
        let fixture = try Fixture()
        let registry = try fixture.builder
            .withInnerCallCheck(fixture.rule(on: Self.secretsFolder).check)
            .buildRegistry()

        let response = try await Fixture.call(Self.documents[0], of: registry)

        #expect(response.contains(PersonRule.deniedCode), "response: \(response)")
        #expect(!response.contains(Self.secretMark), "response: \(response)")
    }

    /// The calls of the snapshots, whose results name the files that changed.
    static let snapshotCalls = ["tools.snapshots.take({})", "tools.snapshots.list({})"]

    @Test("a folder rule denies a snapshot call that names a changed file of the folder", arguments: snapshotCalls)
    func aFolderRuleDeniesTheSnapshotCall(_ call: String) async throws {
        let fixture = try Fixture()
        let store = SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName))
        let session = HookSession(
            sessionID: "session-\(Self.sessionKey)", sessionKey: Self.sessionKey, parentSessionID: nil,
            workingDirectory: fixture.root,
            dataDirectory: TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName))
        try await store.open(sessionKey: Self.sessionKey, owner: session.sessionID, workingDirectory: fixture.root)
        try fixture.repository.write("\(Self.secretMark) four\n", to: Self.secretFile)
        if call == Self.snapshotCalls[1] {
            _ = try await store.take(sessionKey: Self.sessionKey, owner: session.sessionID, trigger: .manual(label: nil))
        }
        let registry = try MultiTool.Builder(mode: .open)
            .withCapability(SnapshotsCapability(store: store))
            .withInnerCallCheck(fixture.rule(on: Self.secretsFolder).check)
            .buildRegistry()

        let output = try await HookSession.$current.withValue(session) {
            try await MultiTool(registry: registry)
                .call(
                    arguments: RunCodeArguments(
                        code: "try { return JSON.stringify(await \(call)); } catch (error) { return String(error); }"))
        }

        #expect(output.contains(PersonRule.deniedCode), "output: \(output)")
    }
}
