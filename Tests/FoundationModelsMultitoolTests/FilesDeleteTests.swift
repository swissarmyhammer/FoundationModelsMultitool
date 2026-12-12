// `FilesDeleteTests` — the behavioral suite of the `Delete` engine: the
// checks that `trash file` of `tools.files` and the `removeFile` mutation run
// before a file goes.
//
// SWE-bench run bench24-1023b, django__django-13933 seq 4183: the model
// called `tools.files.delete({ path })` to remove a scratch test file it had
// made. That name is now an alias of `tools.files.trash` (`FileNamesTests`).
// Each test here calls the engine directly with a removal that deletes, thus
// no test moves a file to the Trash of the user.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

@Suite(.ownsTemporaryDirectories) struct FilesDeleteTests {

    /// The name of the temporary directory of one test, thus a leaked
    /// directory is traceable to this suite.
    private static let testDirectoryName = "FilesDeleteTests"

    /// The scratch test file the model made and then deleted.
    private static let scratchPath = "tests/admin_widgets/test_debug_response.py"

    /// A session root that holds the scratch test file.
    private static func makeRoot() throws -> URL {
        let root = TestSupport.makeTemporaryDirectory(named: testDirectoryName)
        try write("import unittest\n", to: scratchPath, in: root)
        return root
    }

    /// Writes `content` to `path` under `root`, with its folders.
    private static func write(_ content: String, to path: String, in root: URL) throws {
        let url = root.appendingPathComponent(path, isDirectory: false)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(content.utf8).write(to: url)
    }

    /// Whether anything is at `path` under `root`.
    private static func exists(_ path: String, in root: URL) -> Bool {
        FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)
    }

    /// Runs one call of the `Delete` engine over a session rooted at `root`.
    ///
    /// - Parameters:
    ///   - path: The `path` argument.
    ///   - root: The session root.
    ///   - readOnly: Whether the session is read-only.
    ///   - excludePatterns: The exclude patterns of the host.
    /// - Returns: The result of the engine.
    /// - Throws: What the engine throws.
    private static func delete(
        _ path: String, root: URL, readOnly: Bool = false, excludePatterns: [String] = []
    ) async throws -> DeleteResult {
        let context = FileContext(
            root: root, readOnly: readOnly, excludePatterns: excludePatterns, deniedPaths: .none)
        return try await Delete(context: context).call(arguments: DeleteArguments(path: path))
    }

    @Test("the scratch file of the run is deleted")
    func theScratchFileIsDeleted() async throws {
        let root = try Self.makeRoot()

        let value = try await Self.delete(Self.scratchPath, root: root)

        #expect(value.deleted, "\(value)")
        #expect(value.correction == nil)
        #expect(!Self.exists(Self.scratchPath, in: root))
    }

    // MARK: - Corrections

    @Test("a missing path answers a correction")
    func aMissingPathIsCorrective() async throws {
        let root = try Self.makeRoot()

        let value = try await Self.delete("no/such/file.py", root: root)

        #expect(!value.deleted)
        #expect(value.correction != nil)
    }

    @Test("a path outside the root answers a correction and deletes nothing")
    func aPathOutsideTheRootIsCorrective() async throws {
        let root = try Self.makeRoot()
        let outside = TestSupport.makeTemporaryDirectory(named: Self.testDirectoryName + "-outside")
        try Self.write("keep\n", to: "keep.txt", in: outside)

        let value = try await Self.delete(outside.appendingPathComponent("keep.txt").path, root: root)

        #expect(!value.deleted)
        #expect(value.correction != nil)
        #expect(Self.exists("keep.txt", in: outside))
    }

    @Test("a file inside .git answers a correction and stays")
    func aGitInternalIsCorrective() async throws {
        let root = try Self.makeRoot()
        try Self.write("[core]\n", to: ".git/config", in: root)

        let value = try await Self.delete(".git/config", root: root)

        #expect(!value.deleted)
        #expect(value.correction != nil)
        #expect(Self.exists(".git/config", in: root))
    }

    @Test("a file the host exclude patterns name answers a correction and stays")
    func anExcludedFileIsCorrective() async throws {
        let root = try Self.makeRoot()
        try Self.write("{}\n", to: ".acp-agent/state.json", in: root)

        let value = try await Self.delete(".acp-agent/state.json", root: root, excludePatterns: [".acp-agent/"])

        #expect(!value.deleted)
        #expect(value.correction != nil)
        #expect(Self.exists(".acp-agent/state.json", in: root))
    }

    @Test("a read-only session answers a correction and deletes nothing")
    func aReadOnlySessionIsCorrective() async throws {
        let root = try Self.makeRoot()

        let value = try await Self.delete(Self.scratchPath, root: root, readOnly: true)

        #expect(!value.deleted)
        #expect(value.correction != nil)
        #expect(Self.exists(Self.scratchPath, in: root))
    }

    // MARK: - Directories

    @Test("a directory is never deleted, and the correction names removeFolder")
    func aDirectoryIsNeverDeleted() async throws {
        let root = try Self.makeRoot()
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("empty"), withIntermediateDirectories: false)

        let empty = try await Self.delete("empty", root: root)

        #expect(!empty.deleted)
        #expect(empty.correction?.contains("removeFolder of the files group") == true, "\(String(describing: empty))")
        #expect(Self.exists("empty", in: root))
    }
}
