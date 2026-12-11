// `ContentSideAnswerRuleTests` — the answer of a change gives no content of a
// file that the caller cannot read (cards ^gz3trpd).
//
// A change can give an object whose fields read content: the `File` of
// `trashFile` and of `updateFile`, and the snapshot of a take or a rollback,
// with the diffs of its files. A rule on `read file` names the file by its
// place in the work folder, so each such answer must meet the rule of that
// place, or give no content.
//
// Each case has a real folder with a file in a denied folder, whose text holds
// a mark that no path and no document holds.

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

    /// The denied folder, relative to the work folder.
    static let secretsFolder = "secrets"

    /// The text that no answer of a denied read holds.
    static let mark = "hidden-value"

    /// The content of the denied file.
    static let content = "alpha \(mark) one\n"

    /// The new content that a call writes. It does not hold the mark.
    static let newContent = "new words\n"

    /// The operation that reads a file.
    static let readFile = "read file"

    /// The check of the host: the one of each inner call, or the one of each
    /// GraphQL field.
    enum Host: String, CaseIterable {
        /// `withInnerCallCheck(_:)` only.
        case innerCallCheck
        /// `withGraphQLFieldChecks(_:)` only.
        case fieldChecks
    }

    /// The rules that deny the read of the file in the denied folder.
    enum Denial: String, CaseIterable {
        /// A rule on `read file`, of each file.
        case readFile
        /// A rule on `read file`, limited to the denied folder.
        case readFileInFolder
        /// A rule on each read in the denied folder.
        case readsInFolder
    }

    /// The rules that deny `read file` and let each change run.
    static let commandDenials: [Denial] = [.readFile, .readFileInFolder]

    /// Each spelling of the denied folder of a work folder.
    ///
    /// - Parameter root: The work folder.
    /// - Returns: The spellings, each as the prefix of an absolute path.
    static func secretSpellings(in root: URL) -> [String] {
        let url = root.appendingPathComponent(secretsFolder, isDirectory: true)
        let resolved = url.resolvingSymlinksInPath().path(percentEncoded: false)
        return [url.path(percentEncoded: false), resolved, "/private" + resolved]
    }

    /// The rule of a denial about the work folder `root`.
    ///
    /// - Parameters:
    ///   - denial: The denial.
    ///   - root: The work folder.
    /// - Returns: The rule.
    static func rule(_ denial: Denial, in root: URL) -> PersonRule {
        let folders = secretSpellings(in: root)
        return switch denial {
        case .readFile: PersonRule(commands: [readFile])
        case .readFileInFolder: PersonRule(commands: [readFile], folders: folders)
        case .readsInFolder: PersonRule(actions: [.read], folders: folders)
        }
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
        return try await ToolContext.$current.withValue(LeasedSession().context) {
            try await tool.call(arguments: GraphQLArguments(query: document))
        }
    }

    /// A work folder with one file in the denied folder.
    struct Fixture {
        /// The work folder.
        let root = TestSupport.makeTemporaryDirectory(named: "ContentSideAnswerRuleTests")

        /// The name of the file. It is unique, so that the test can remove it
        /// from the Trash.
        let name = "key-\(UUID().uuidString).txt"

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

        /// The text of the denied file.
        ///
        /// - Returns: The text.
        /// - Throws: An error of the read.
        func secretText() throws -> String {
            try String(contentsOf: root.appendingPathComponent(secretFile), encoding: .utf8)
        }

        /// Runs one document under a rule.
        ///
        /// - Parameters:
        ///   - document: The document.
        ///   - host: The check of the host.
        ///   - denial: The denial of the rule.
        /// - Returns: The response.
        /// - Throws: An error of the build or of the call.
        func graphQL(_ document: String, host: Host, _ denial: Denial) async throws -> String {
            let builder = MultiTool.Builder(mode: .open)
                .withFiles(root: root)
            let rule = ContentSideAnswerRuleTests.rule(denial, in: root)
            return try await ContentSideAnswerRuleTests.call(
                document, of: try ContentSideAnswerRuleTests.checked(builder, by: host, rule: rule).buildRegistry())
        }

        /// Removes the trashed file from the Trash, so that a run of the test
        /// leaves nothing there.
        func emptyTrash() {
            let trash = try? FileManager.default.url(
                for: .trashDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            if let trash {
                try? FileManager.default.removeItem(at: trash.appendingPathComponent(name))
            }
        }
    }

    // MARK: - trashFile

    @Test(
        "the file that trashFile gives has no content of a file that the caller cannot read",
        arguments: Host.allCases, Denial.allCases)
    func theTrashedFileGivesNoContent(_ host: Host, _ denial: Denial) async throws {
        let fixture = try Fixture()
        defer { fixture.emptyTrash() }

        let response = try await fixture.graphQL(
            #"mutation { files { trash(input: { id: "\#(fixture.secretFile)" }) { text size } } }"#,
            host: host, denial)

        #expect(!response.contains(Self.mark), "response: \(response)")
        #expect(!response.contains(#""size":\#(Self.content.utf8.count)"#), "response: \(response)")
    }

    @Test("the file that trashFile gives has no text and no size, also with no rule on the file")
    func theTrashedFileHasNoTextAndNoSize() async throws {
        let fixture = try Fixture()
        defer { fixture.emptyTrash() }

        let response = try await fixture.graphQL(
            #"mutation { files { trash(input: { id: "\#(fixture.secretFile)" }) { path text size } } }"#,
            host: .innerCallCheck, .readFileInFolder)

        #expect(response.contains(#""text":null"#), "response: \(response)")
        #expect(response.contains(#""size":null"#), "response: \(response)")
        #expect(response.contains(fixture.name), "response: \(response)")
    }

    // MARK: - updateFile

    @Test(
        "updateFile with find and replace is refused when the caller cannot read the file",
        arguments: commandDenials)
    func anUpdateByContentIsRefused(_ denial: Denial) async throws {
        let fixture = try Fixture()

        let response = try await fixture.graphQL(
            #"mutation { files { update(input: { id: "\#(fixture.secretFile)", find: ["alpha"], "#
                + #"replace: ["beta"] }) { text } } }"#, host: .innerCallCheck, denial)

        #expect(response.contains("FILE_EDIT_NEEDS_READ"), "response: \(response)")
        #expect(!response.contains(Self.mark), "response: \(response)")
        #expect(try fixture.secretText() == Self.content)
    }

    @Test("updateFile with the whole content gives only the content of the call", arguments: commandDenials)
    func aWholeUpdateGivesTheContentOfTheCall(_ denial: Denial) async throws {
        let fixture = try Fixture()

        let response = try await fixture.graphQL(
            #"mutation { files { update(input: { id: "\#(fixture.secretFile)", content: "new words\n" }) "#
                + "{ text } } }", host: .innerCallCheck, denial)

        #expect(response.contains(#""text":"new words\n""#), "response: \(response)")
        #expect(!response.contains(Self.mark), "response: \(response)")
        #expect(try fixture.secretText() == Self.newContent)
    }

    // MARK: - The snapshots

    /// A git work folder with a snapshot store and one open session, whose
    /// first checkpoint changed the denied file.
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

        /// The denied file, relative to the work folder.
        static let secretFile = "\(ContentSideAnswerRuleTests.secretsFolder)/key.txt"

        /// Commits the denied file, opens the session, changes the file and
        /// takes a checkpoint of the change.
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
        "the diffs of a snapshot have no content of a file that the caller cannot read",
        arguments: diffDocuments, Host.allCases)
    func theDiffOfASnapshotGivesNoContent(_ document: String, _ host: Host) async throws {
        for denial in Self.commandDenials {
            let snapshots = try await Snapshots()

            let rule = Self.rule(denial, in: snapshots.repository.workDirectory)
            let response = try await snapshots.graphQL(document, host: host, under: rule)

            // A field check on `read file` sees the diff field, and refuses the whole document.
            #expect(
                response.contains(Snapshots.secretFile) || response.contains(PersonRule.deniedCode),
                "\(denial) response: \(response)")
            #expect(!response.contains(Self.mark), "\(denial) response: \(response)")
        }
    }

    @Test("the diffs of a snapshot keep the content of a file that the caller can read")
    func theDiffOfAnOpenSnapshotKeepsItsContent() async throws {
        let snapshots = try await Snapshots()

        let rule = PersonRule(commands: [Self.readFile], folders: ["/nowhere/"])

        let response = try await snapshots.graphQL(Self.diffDocuments[0], host: .innerCallCheck, under: rule)

        #expect(response.contains(Self.mark), "response: \(response)")
    }
}
