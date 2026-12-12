// `ContentSideAnswerRuleTests` — the answer of a change gives no content of a
// file when the caller cannot read (cards ^gz3trpd).
//
// A change can give an object whose fields read content: the `File` of
// `updateFile`, and the snapshot of a take or a rollback, with the diffs of its
// files. A rule on `read file` must stop each such answer, or the answer gives
// no content.
//
// Each case has a real folder with a file whose text holds a mark that no path
// and no document holds.

import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsHooks
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Behavioral tests for the answers of a change under a rule on the read of a
/// file.
@Suite("ContentSideAnswerRuleTests", .ownsTemporaryDirectories)
struct ContentSideAnswerRuleTests {

    /// The folder of the file, relative to the work folder.
    static let secretsFolder = "secrets"

    /// The text that no answer of a refused read holds.
    static let mark = "hidden-value"

    /// The content of the file.
    static let content = "alpha \(mark) one\n"

    /// The new content that a call writes. It does not hold the mark.
    static let newContent = "new words\n"

    /// The operation that reads a file.
    static let readFile = "read file"

    /// The rule that denies `read file` and lets each change run.
    static let readRule = PersonRule(commands: [readFile])

    /// The check of the host: the one of each inner call, or the one of each
    /// GraphQL field.
    enum Host: String, CaseIterable {
        /// `withInnerCallCheck(_:)` only.
        case innerCallCheck
        /// `withGraphQLFieldChecks(_:)` only.
        case fieldChecks
    }

    /// A builder with the check of a rule.
    ///
    /// - Parameters:
    ///   - builder: The builder.
    ///   - host: The check of the host.
    ///   - rule: The rule.
    /// - Returns: The builder.
    static func checked(_ builder: MultiTool.Builder, by host: Host, rule: PersonRule) -> MultiTool.Builder {
        switch host {
        case .innerCallCheck: builder.withInnerCallCheck(rule.check)
        case .fieldChecks: builder.withGraphQLFieldChecks([rule.fieldCheck])
        }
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

    /// A work folder with one file.
    struct Fixture {
        /// The work folder.
        let root = TestSupport.makeTemporaryDirectory(named: "ContentSideAnswerRuleTests")

        /// The name of the file.
        let name = "key.txt"

        /// The file, relative to the work folder.
        var secretFile: String { "\(ContentSideAnswerRuleTests.secretsFolder)/\(name)" }

        /// Makes the folder and its file.
        ///
        /// - Throws: An error of a write.
        init() throws {
            try FileManager.default.createDirectory(
                at: root.appendingPathComponent(ContentSideAnswerRuleTests.secretsFolder),
                withIntermediateDirectories: true)
            try ContentSideAnswerRuleTests.content.write(
                to: root.appendingPathComponent(secretFile), atomically: true, encoding: .utf8)
        }

        /// The text of the file.
        ///
        /// - Returns: The text.
        /// - Throws: An error of the read.
        func secretText() throws -> String {
            try String(contentsOf: root.appendingPathComponent(secretFile), encoding: .utf8)
        }

        /// Runs one document under the rule on `read file`.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - host: The check of the host.
        /// - Returns: The response.
        /// - Throws: An error of the build or of the call.
        func graphQL(_ document: String, host: Host) async throws -> String {
            let builder = try MultiTool.Builder(mode: .open).withFiles(root: root, folderWatch: .none)
            return try await ContentSideAnswerRuleTests.call(
                document,
                of: try ContentSideAnswerRuleTests.checked(builder, by: host, rule: ContentSideAnswerRuleTests.readRule).buildRegistry())
        }
    }

    // MARK: - updateFile

    @Test("updateFile with find and replace is refused when the caller cannot read the file")
    func anUpdateByContentIsRefused() async throws {
        let fixture = try Fixture()

        let response = try await fixture.graphQL(
            #"mutation { files { update(input: { id: "\#(fixture.secretFile)", find: ["alpha"], "#
                + #"replace: ["beta"] }) { text } } }"#, host: .innerCallCheck)

        #expect(response.contains("FILE_EDIT_NEEDS_READ"), "response: \(response)")
        #expect(!response.contains(Self.mark), "response: \(response)")
        #expect(try fixture.secretText() == Self.content)
    }

    @Test("updateFile with the whole content gives only the content of the call")
    func aWholeUpdateGivesTheContentOfTheCall() async throws {
        let fixture = try Fixture()

        let response = try await fixture.graphQL(
            #"mutation { files { update(input: { id: "\#(fixture.secretFile)", content: "new words\n" }) "#
                + "{ text } } }", host: .innerCallCheck)

        #expect(response.contains(#""text":"new words\n""#), "response: \(response)")
        #expect(!response.contains(Self.mark), "response: \(response)")
        #expect(try fixture.secretText() == Self.newContent)
    }

    // MARK: - The snapshots

    /// A git work folder with a snapshot store and one open session, whose
    /// first checkpoint changed a file.
    struct Snapshots {
        /// The session key of the store.
        static let sessionKey = "content-side-answer"

        /// The id of the session.
        static let sessionID = "session-\(sessionKey)"

        /// The repository.
        let repository: TemporaryGitRepository

        /// The store.
        let store = SnapshotStore(directory: TestSupport.makeTemporaryDirectory(named: "ContentSideAnswerRuleTests"))

        /// The session that a call binds.
        let session: HookSession

        /// The file, relative to the work folder.
        static let secretFile = "\(ContentSideAnswerRuleTests.secretsFolder)/key.txt"

        /// Commits the file, opens the session, changes the file and takes a
        /// checkpoint of the change.
        ///
        /// - Throws: An error of the repository or of the store.
        init() async throws {
            repository = try TemporaryGitRepository()
            try repository.write("\(ContentSideAnswerRuleTests.mark) one\n", to: Self.secretFile)
            try repository.commit(message: "one")
            session = HookSession(
                sessionID: Self.sessionID, sessionKey: Self.sessionKey, parentSessionID: nil,
                workingDirectory: repository.workDirectory,
                dataDirectory: TestSupport.makeTemporaryDirectory(named: "ContentSideAnswerRuleTests"))
            try await store.open(
                sessionKey: Self.sessionKey, owner: Self.sessionID, workingDirectory: repository.workDirectory)
            try repository.write("\(ContentSideAnswerRuleTests.mark) two\n", to: Self.secretFile)
            _ = try await store.take(sessionKey: Self.sessionKey, owner: Self.sessionID, trigger: .manual(label: nil))
        }

        /// Runs one document of the group `snapshots` under a rule.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - host: The check of the host.
        ///   - rule: The rule.
        /// - Returns: The response.
        /// - Throws: An error of the build or of the call.
        func graphQL(_ document: String, host: Host, under rule: PersonRule) async throws -> String {
            let builder = try MultiTool.Builder(mode: .open)
                .withCapability(SnapshotsCapability(store: store, sessionKey: { _ in Self.sessionKey }))
            let registry = try ContentSideAnswerRuleTests.checked(builder, by: host, rule: rule).buildRegistry()
            return try await HookSession.$current.withValue(session) {
                try await ContentSideAnswerRuleTests.call(document, of: registry)
            }
        }
    }

    /// The documents whose answer has the diffs of a snapshot: a read of one,
    /// and a rollback, whose answer is the new snapshot.
    static let diffDocuments = [
        #"{ snapshots { show(id: "\#(Snapshots.sessionID):1") { changes { path diff } } } }"#,
        #"mutation { snapshots { rollbackSnapshot(input: { id: "\#(Snapshots.sessionID):0" }) "#
            + "{ changes { path diff } } } }",
    ]

    @Test(
        "the diffs of a snapshot have no content when the caller cannot read",
        arguments: diffDocuments, Host.allCases)
    func theDiffOfASnapshotGivesNoContent(_ document: String, _ host: Host) async throws {
        let snapshots = try await Snapshots()

        let response = try await snapshots.graphQL(document, host: host, under: Self.readRule)

        // A field check on `read file` sees the diff field, and refuses the whole document.
        #expect(
            response.contains(Snapshots.secretFile) || response.contains(PersonRule.deniedCode),
            "response: \(response)")
        #expect(!response.contains(Self.mark), "response: \(response)")
    }

    @Test("the diffs of a snapshot keep the content when the caller can read")
    func theDiffOfAnOpenSnapshotKeepsItsContent() async throws {
        let snapshots = try await Snapshots()

        let rule = PersonRule(commands: ["show session"])

        let response = try await snapshots.graphQL(Self.diffDocuments[0], host: .innerCallCheck, under: rule)

        #expect(response.contains(Self.mark), "response: \(response)")
    }
}
