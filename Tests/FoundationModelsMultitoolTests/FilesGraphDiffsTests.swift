// `FilesGraphDiffsTests` — the diffs of the `files` GraphQL endpoint
// (MT-11): each file of the work tree that differs from HEAD, with its
// unified diff, read with libgit2 in the process.
//
// Each case uses its own temporary repository. No case starts a `git`
// process.

import CryptoKit
import Foundation
import FoundationModelsExtras
import TelemetryTestSupport
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Tests for the `diffs` and `diff` queries of ``FilesGraph``.
@Suite("FilesGraphDiffsTests", .ownsTemporaryDirectories, .timeLimit(.minutes(1)))
struct FilesGraphDiffsTests {

    /// The selection of each diff that a case reads.
    private static let selection = "{ id path oldPath status diff }"

    /// The text of `a.txt` in the first commit.
    private static let text = "one\ntwo\n"

    /// The mode of a file that no process can read.
    private static let unreadableFileMode = 0o000

    /// The mode of a file that the owner can read and write.
    private static let openFileMode = 0o644

    /// The endpoint over the work folder of a repository. The case keeps the
    /// repository until its end: the release of the repository removes its
    /// folder.
    ///
    /// - Parameter repository: The repository.
    /// - Returns: The endpoint.
    private static func graph(of repository: TemporaryGitRepository) -> FilesGraph {
        FilesGraph(context: FileContext(root: repository.workDirectory, deniedPaths: .none), folderWatch: .none)
    }

    /// A repository whose first commit holds `a.txt` and `b.txt`.
    ///
    /// - Returns: The repository.
    private static func committedRepository() throws -> TemporaryGitRepository {
        let repository = try TemporaryGitRepository()
        try repository.write(text, to: "a.txt")
        try repository.write("keep\n", to: "b.txt")
        try repository.commit(message: "first")
        return repository
    }

    /// Reads the `diffs` list of an endpoint.
    ///
    /// - Parameter graph: The endpoint.
    /// - Returns: The diffs.
    private static func diffs(of graph: FilesGraph) async throws -> [[String: Any]] {
        try await GraphQLReply.run("{ diffs \(selection) }", on: graph).list("diffs")
    }

    @Test("a changed file gives MODIFIED and a unified diff from HEAD to the work tree")
    func aChangedFileGivesItsDiff() async throws {
        let repository = try Self.committedRepository()
        try repository.write("one\nTWO\n", to: "a.txt")

        let diffs = try await Self.diffs(of: Self.graph(of: repository))

        #expect(
            diffs.map { [$0["id"], $0["path"], $0["status"], $0["diff"]] as? [String] }
                == [[
                    "a.txt", "a.txt", "MODIFIED",
                    "diff --git a/a.txt b/a.txt\n--- a/a.txt\n+++ b/a.txt\n@@ -1,2 +1,2 @@\n one\n-two\n+TWO\n"
                ]])
    }

    @Test("an untracked file gives ADDED")
    func anUntrackedFileIsAdded() async throws {
        let repository = try Self.committedRepository()
        try repository.write("new\n", to: "c.txt")

        let diffs = try await Self.diffs(of: Self.graph(of: repository))

        #expect(diffs.map { [$0["path"], $0["status"]] as? [String] } == [["c.txt", "ADDED"]])
    }

    @Test("a removed file gives DELETED")
    func aRemovedFileIsDeleted() async throws {
        let repository = try Self.committedRepository()
        try FileManager.default.removeItem(at: repository.workDirectory.appendingPathComponent("b.txt"))

        let diffs = try await Self.diffs(of: Self.graph(of: repository))

        #expect(diffs.map { [$0["path"], $0["status"]] as? [String] } == [["b.txt", "DELETED"]])
    }

    @Test("a staged rename gives RENAMED with the old path")
    func aStagedRenameIsRenamed() async throws {
        let repository = try Self.committedRepository()
        try repository.stageRename(from: "b.txt", to: "c.txt")

        let diffs = try await Self.diffs(of: Self.graph(of: repository))

        #expect(
            diffs.map { [$0["path"], $0["oldPath"], $0["status"]] as? [String] } == [["c.txt", "b.txt", "RENAMED"]])
    }

    @Test("a clean work tree gives no diff")
    func aCleanTreeGivesNoDiff() async throws {
        let repository = try Self.committedRepository()

        let diffs = try await Self.diffs(of: Self.graph(of: repository))

        #expect(diffs.isEmpty && FileManager.default.fileExists(atPath: repository.workDirectory.path))
    }

    @Test("a folder in no repository gives no diff and no error")
    func aFolderInNoRepositoryGivesNoDiff() async throws {
        let root = TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: "FilesGraphDiffsTests"))
        let graph = FilesGraph(context: FileContext(root: root, deniedPaths: .none), folderWatch: .none)

        let reply = try await GraphQLReply.run("{ diffs { path } }", on: graph)

        #expect(try reply.list("diffs").isEmpty && reply.codes.isEmpty)
    }

    @Test("a work-tree file that cannot be read logs the read failure at the error level")
    func anUnreadableWorkTreeFileLogsTheFailure() async throws {
        let repository = try Self.committedRepository()
        try repository.write("new\n", to: "c.txt")
        let path = repository.workDirectory.appendingPathComponent("c.txt").path
        try FileManager.default.setAttributes([.posixPermissions: Self.unreadableFileMode], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: Self.openFileMode], ofItemAtPath: path) }
        let root = TestSupport.canonicalDirectory(repository.workDirectory)

        let records = try await TelemetryCapture.run(forbidding: []) { context in
            _ = try FilesGraphDiffReader(root: root).diffs()
            return LogReadback.records(.diffWorkTreeReadFailed, in: context)
        }

        #expect(records.map(\.level) == [.error])
    }

    /// A part of the repository that libgit2 cannot read.
    enum UnreadablePart: CaseIterable, Sendable {
        /// The index, which the status needs.
        case index

        /// The object of the text of `a.txt` in HEAD.
        case fileOfHead

        /// The path of the part, relative to the work folder.
        var path: String {
            switch self {
            case .index:
                return ".git/index"
            case .fileOfHead:
                let object = Data("blob \(FilesGraphDiffsTests.text.utf8.count)\0\(FilesGraphDiffsTests.text)".utf8)
                let id = Insecure.SHA1.hash(data: object).map { String(format: "%02x", $0) }.joined()
                return ".git/objects/\(id.prefix(2))/\(id.dropFirst(2))"
            }
        }

        /// The text that the message must have: what cannot be read.
        var subject: String {
            switch self {
            case .index: "the status of the repository"
            case .fileOfHead: "the file a.txt of HEAD"
            }
        }
    }

    @Test(
        "a repository that libgit2 cannot read gives GIT_FAILED, with no path of the disk",
        arguments: UnreadablePart.allCases, ["{ diffs { path } }", #"{ diff(path: "a.txt") { path } }"#])
    func anUnreadableRepositoryGivesNoPathOfTheDisk(part: UnreadablePart, document: String) async throws {
        let repository = try Self.committedRepository()
        try repository.write("one\nTWO and more\n", to: "a.txt")
        let path = repository.workDirectory.appendingPathComponent(part.path).path
        try FileManager.default.setAttributes([.posixPermissions: Self.unreadableFileMode], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: Self.openFileMode], ofItemAtPath: path) }

        let reply = try await GraphQLReply.run(document, on: Self.graph(of: repository))

        #expect(reply.codes == ["GIT_FAILED"])
        let message = try #require(reply.messages.first)
        // The name of the folder is in each form of its path, for example with
        // /var and with /private/var.
        #expect(!message.contains(repository.workDirectory.lastPathComponent), "message: \(message)")
        #expect(message.contains(part.subject), "message: \(message)")
    }

    @Test("diff gives the diff of one changed file")
    func diffGivesOneFile() async throws {
        let repository = try Self.committedRepository()
        try repository.write("one\nTWO\n", to: "a.txt")
        try repository.write("new\n", to: "c.txt")

        let graph = Self.graph(of: repository)

        let diff = try await GraphQLReply.run("{ diff(path: \"c.txt\") { path status } }", on: graph).object("diff")

        #expect([diff["path"], diff["status"]] as? [String] == ["c.txt", "ADDED"])
    }

    @Test("diff gives null for a file with no change")
    func diffGivesNullForAnUnchangedFile() async throws {
        let repository = try Self.committedRepository()

        let reply = try await GraphQLReply.run("{ diff(path: \"b.txt\") { path } }", on: Self.graph(of: repository))

        #expect(reply.isNull("diff") && reply.codes.isEmpty, "errors: \(reply.messages)")
    }

    @Test("diff refuses a path outside the session folder with PATH_REFUSED")
    func diffRefusesAPathOutsideTheRoot() async throws {
        let repository = try Self.committedRepository()

        let graph = Self.graph(of: repository)

        let reply = try await GraphQLReply.run("{ diff(path: \"/etc/hosts\") { path } }", on: graph)

        #expect(reply.codes == ["PATH_REFUSED"])
    }
}
