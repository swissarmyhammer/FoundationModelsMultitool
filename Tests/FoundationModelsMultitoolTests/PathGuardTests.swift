import Foundation
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for the plain path lookup of ``PathGuard``: relative
/// paths start at the root, `.` and `..` resolve, a path outside the roots
/// gets one plain message, and each target rule says what is (not) there.
@Suite(.ownsTemporaryDirectories) struct PathGuardTests {
    // MARK: Temp-directory helpers

    /// The unique final directory-name component of a temporary directory.
    ///
    /// macOS routes the temporary directory through the `/var` ->
    /// `/private/var` symlink, thus a prefix comparison of a resolved
    /// absolute path against a raw temporary URL does not hold. The unique
    /// UUID-bearing directory name appears in the resolved path only when
    /// resolution went through that session root. Thus an assertion that the
    /// resolved path contains this name proves resolution used the session
    /// root and not the process current directory.
    private static func uniqueName(_ url: URL) -> String {
        url.lastPathComponent
    }

    // MARK: Empty paths

    @Test func refusesEmptyAndWhitespacePath() {
        let guardUnderTest = PathGuard(root: URL(fileURLWithPath: "/tmp"))
        #expect(throws: PathViolation.self) { try guardUnderTest.validatePath("").get() }
        #expect(throws: PathViolation.self) { try guardUnderTest.validatePath("   ").get() }
        // Rust's `str::trim` covers the full Unicode whitespace set, and that
        // set includes newlines. Thus a newline-only path is empty, and the
        // guard must reject it too.
        #expect(throws: PathViolation.self) { try guardUnderTest.validatePath("\n").get() }
    }

    // MARK: Session-root (never CWD) relative resolution

    @Test func resolvesRelativePathAgainstSessionRootNotProcessDirectory() throws {
        let sessionRoot = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let file = sessionRoot.appendingPathComponent("relative.txt")
        try "content".write(to: file, atomically: true, encoding: .utf8)

        let guardUnderTest = PathGuard(root: sessionRoot)
        let resolved = try guardUnderTest.validatePath("relative.txt").get()

        // The relative path must resolve under the session root, never
        // under the process current directory (which does not contain
        // relative.txt).
        #expect(resolved.path.contains(Self.uniqueName(sessionRoot)))
        #expect(resolved.lastPathComponent == "relative.txt")
    }

    @Test func resolvesNestedRelativePathAgainstSessionRoot() throws {
        let sessionRoot = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let nested = sessionRoot.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try "content".write(to: nested.appendingPathComponent("file.txt"), atomically: true, encoding: .utf8)

        let guardUnderTest = PathGuard(root: sessionRoot)
        let resolved = try guardUnderTest.validatePath("nested/file.txt").get()
        #expect(resolved.path.contains(Self.uniqueName(sessionRoot)))
        #expect(resolved.path.hasSuffix("/nested/file.txt"))
    }

    // MARK: Workspace-boundary enforcement

    @Test func acceptsNonexistentTargetInsideWorkspace() throws {
        let workspace = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let guardUnderTest = PathGuard(root: workspace, workspaceRoot: workspace)
        // A not-yet-created write target directly under the workspace passes.
        let target = workspace.appendingPathComponent("new-file.txt")
        let resolved = try guardUnderTest.validatePath(target.path).get()
        #expect(resolved.lastPathComponent == "new-file.txt")
    }

    @Test func acceptsNonexistentTargetViaDeepestExistingParentInsideWorkspace() throws {
        let workspace = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        // The subdirectory exists but the target file does not. Thus the
        // boundary check reconstructs the target from its deepest existing
        // parent (the subdirectory) and confirms the reconstructed path is
        // inside.
        let subdirectory = workspace.appendingPathComponent("subdir", isDirectory: true)
        try FileManager.default.createDirectory(at: subdirectory, withIntermediateDirectories: true)

        let guardUnderTest = PathGuard(root: workspace, workspaceRoot: workspace)
        let target = subdirectory.appendingPathComponent("new-file.txt")
        let resolved = try guardUnderTest.validatePath(target.path).get()
        #expect(resolved.path.hasSuffix("/subdir/new-file.txt"))
    }

    @Test func rejectsExistingTargetOutsideWorkspace() throws {
        let workspace = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let outside = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let outsideFile = outside.appendingPathComponent("secret.txt")
        try "secret".write(to: outsideFile, atomically: true, encoding: .utf8)

        let guardUnderTest = PathGuard(root: workspace, workspaceRoot: workspace)
        let result = guardUnderTest.validatePath(outsideFile.path)
        #expect(throws: PathViolation.self) { try result.get() }
        if case .failure(let violation) = result {
            #expect(violation.message.lowercased().contains("outside the root"))
        }
    }

    @Test func rejectsNonexistentTargetOutsideWorkspaceViaDeepestExistingParent() throws {
        let workspace = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let outside = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        // The subdirectory exists but the target file does not. Thus the
        // boundary check reconstructs the target from its deepest existing
        // parent (the outside subdirectory) and rejects it because it is
        // outside the workspace.
        let subdirectory = outside.appendingPathComponent("subdir", isDirectory: true)
        try FileManager.default.createDirectory(at: subdirectory, withIntermediateDirectories: true)

        let guardUnderTest = PathGuard(root: workspace, workspaceRoot: workspace)
        let target = subdirectory.appendingPathComponent("new-file.txt")
        let result = guardUnderTest.validatePath(target.path)
        #expect(throws: PathViolation.self) { try result.get() }
        if case .failure(let violation) = result {
            #expect(violation.message.lowercased().contains("outside the root"))
        }
    }

    // MARK: Absent folders

    /// The default rule refuses a path whose folders are absent. The
    /// `.accepted` rule takes the same path, and gives the resolved path below
    /// the session root. The git verbs read a file at an older ref, and a
    /// later commit can have removed its folders.
    @Test func acceptsAbsentFoldersInsideWorkspaceOnlyWhenTheRuleAcceptsThem() throws {
        let workspace = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let guardUnderTest = PathGuard(root: workspace, workspaceRoot: workspace)

        let refusal = try #require(throws: PathViolation.self) {
            try guardUnderTest.validatePath("gone/dir/a.txt").get()
        }
        let resolved = try guardUnderTest.validatePath("gone/dir/a.txt", absentFolders: .accepted).get()

        #expect(refusal.message.contains("Parent directory does not exist"))
        #expect(resolved.path.contains(Self.uniqueName(workspace)))
        #expect(resolved.path.hasSuffix("/gone/dir/a.txt"))
    }

    /// Absent folders outside the workspace stay outside: the boundary check
    /// starts from the deepest folder that the disk holds.
    @Test func rejectsAbsentFoldersOutsideWorkspace() throws {
        let workspace = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let outside = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let target = outside.appendingPathComponent("gone/dir/a.txt", isDirectory: false)

        let guardUnderTest = PathGuard(root: workspace, workspaceRoot: workspace)
        let violation = try #require(throws: PathViolation.self) {
            try guardUnderTest.validatePath(target.path, absentFolders: .accepted).get()
        }

        #expect(violation.message.lowercased().contains("outside the root"))
    }

    // MARK: Multi-root confinement

    /// A path inside a secondary root validates. A sibling path outside each
    /// configured root is rejected, and the rejection names each in-scope
    /// root.
    @Test func validatesPathInSecondaryRootAndRejectsSiblingOutsideAllRoots() throws {
        let primary = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let secondary = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let sibling = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")

        let vendoredFile = secondary.appendingPathComponent("vendored.txt")
        try "content".write(to: vendoredFile, atomically: true, encoding: .utf8)
        let siblingFile = sibling.appendingPathComponent("outside.txt")
        try "content".write(to: siblingFile, atomically: true, encoding: .utf8)

        let guardUnderTest = PathGuard(
            root: primary, workspaceRoot: primary, additionalWorkspaceRoots: [secondary]
        )

        // The secondary root validates the same way the primary root does.
        let resolved = try guardUnderTest.validatePath(vendoredFile.path).get()
        #expect(resolved.lastPathComponent == "vendored.txt")

        // A sibling directory that is not a configured root is rejected,
        // and the message names both roots that were in scope.
        let result = guardUnderTest.validatePath(siblingFile.path)
        #expect(throws: PathViolation.self) { try result.get() }
        if case .failure(let violation) = result {
            #expect(violation.message.lowercased().contains("outside the root"))
            #expect(violation.message.contains(Self.uniqueName(primary)))
            #expect(violation.message.contains(Self.uniqueName(secondary)))
        }
    }

    /// A relative path resolves against the primary root only, even when the
    /// same filename also exists (and would match) inside a secondary root.
    @Test func relativePathResolvesAgainstPrimaryRootOnlyEvenWhenSecondaryRootMatches() throws {
        let primary = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let secondary = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        try "primary".write(to: primary.appendingPathComponent("shared.txt"), atomically: true, encoding: .utf8)
        try "secondary".write(to: secondary.appendingPathComponent("shared.txt"), atomically: true, encoding: .utf8)

        let guardUnderTest = PathGuard(
            root: primary, workspaceRoot: primary, additionalWorkspaceRoots: [secondary]
        )
        let resolved = try guardUnderTest.validatePath("shared.txt").get()
        #expect(resolved.path.contains(Self.uniqueName(primary)))
        #expect(!resolved.path.contains(Self.uniqueName(secondary)))
    }

    /// Overlapping and nested roots configured fully within
    /// `additionalWorkspaceRoots` (disjoint from the primary
    /// `workspaceRoot`) do not produce double-validation or inconsistent
    /// results: a path inside the nested root still validates exactly once.
    /// The primary root is deliberately unrelated to `outer` and `inner`,
    /// thus a passing result here proves `additionalWorkspaceRoots` is
    /// load-bearing — this would fail if the additional-roots set were
    /// silently ignored, and it would be merely redundant with a
    /// fully-nested primary configuration.
    @Test func overlappingAndNestedRootsProduceConsistentResults() throws {
        let primary = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let outer = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let inner = outer.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        let file = inner.appendingPathComponent("file.txt")
        try "content".write(to: file, atomically: true, encoding: .utf8)

        let guardUnderTest = PathGuard(
            root: primary, workspaceRoot: primary, additionalWorkspaceRoots: [outer, inner]
        )
        // `outer` and `inner` both contain `file.txt`. Validation still
        // succeeds exactly once regardless of the overlap.
        let resolved = try guardUnderTest.validatePath(file.path).get()
        #expect(resolved.lastPathComponent == "file.txt")

        // A path outside each configured root — the primary included — is
        // still rejected.
        let outsideDirectory = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let outsideFile = outsideDirectory.appendingPathComponent("outside.txt")
        try "content".write(to: outsideFile, atomically: true, encoding: .utf8)
        let outsideResult = guardUnderTest.validatePath(outsideFile.path)
        #expect(throws: PathViolation.self) { try outsideResult.get() }
    }

    /// An additional root that is absent from the disk (for example, one that
    /// was deleted or never existed) does not poison the lookup: a path within
    /// the primary root continues to validate.
    @Test func toleratesAnAbsentAdditionalRootAndStillValidatesThePrimaryRoot() throws {
        let primary = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let file = primary.appendingPathComponent("ok.txt")
        try "content".write(to: file, atomically: true, encoding: .utf8)
        let missingRoot = primary.appendingPathComponent("does-not-exist-root", isDirectory: true)

        let guardUnderTest = PathGuard(
            root: primary, workspaceRoot: primary, additionalWorkspaceRoots: [missingRoot]
        )
        let resolved = try guardUnderTest.validatePath(file.path).get()
        #expect(resolved.lastPathComponent == "ok.txt")
    }

    /// When *every* configured root is absent from the disk, a path that is not
    /// below one of them is still outside.
    @Test func rejectsEverythingWhenEveryConfiguredRootIsAbsent() throws {
        let primary = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let file = primary.appendingPathComponent("file.txt")
        try "content".write(to: file, atomically: true, encoding: .utf8)
        let missingWorkspace = primary.appendingPathComponent("does-not-exist", isDirectory: true)

        let guardUnderTest = PathGuard(root: primary, workspaceRoot: missingWorkspace)
        let result = guardUnderTest.validatePath(file.path)
        #expect(throws: PathViolation.self) { try result.get() }
    }

    /// Single-root construction (the pre-existing initializer shape, with no
    /// `additionalWorkspaceRoots` argument) stays source-compatible.
    @Test func existingSingleRootConstructionRemainsSourceCompatible() {
        let workspace = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let guardUnderTest = PathGuard(root: workspace, workspaceRoot: workspace)
        #expect(guardUnderTest.workspaceRoot == workspace)
        #expect(guardUnderTest.additionalWorkspaceRoots.isEmpty)
    }

    // MARK: Per-operation target checks

    @Test func rejectsReadOfDirectoryAsNonRegularFile() {
        let directory = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let guardUnderTest = PathGuard(root: directory)
        let result = guardUnderTest.checkTarget(directory, for: .read)
        #expect(throws: PathViolation.self) { try result.get() }
        if case .failure(let violation) = result {
            #expect(violation.message.lowercased().contains("regular file"))
        }
    }

    @Test func rejectsWriteWithMissingParentDirectory() {
        let directory = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let guardUnderTest = PathGuard(root: directory)
        let target = directory.appendingPathComponent("missing-parent/file.txt")
        let result = guardUnderTest.checkTarget(target, for: .write)
        #expect(throws: PathViolation.self) { try result.get() }
        if case .failure(let violation) = result {
            #expect(violation.message.lowercased().contains("parent directory does not exist"))
        }
    }

    @Test func rejectsEditOfNonexistentFile() {
        let directory = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let guardUnderTest = PathGuard(root: directory)
        let target = directory.appendingPathComponent("nope.txt")
        let result = guardUnderTest.checkTarget(target, for: .edit)
        #expect(throws: PathViolation.self) { try result.get() }
        if case .failure(let violation) = result {
            #expect(violation.message.lowercased().contains("non-existent"))
        }
    }

    // MARK: Delete target checks

    @Test func acceptsDeleteOfExistingRegularFile() throws {
        let directory = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let file = directory.appendingPathComponent("victim.txt")
        try "content".write(to: file, atomically: true, encoding: .utf8)

        let guardUnderTest = PathGuard(root: directory)
        let resolved = try guardUnderTest.validate(file.path, for: .delete).get()
        #expect(resolved.lastPathComponent == "victim.txt")
    }

    @Test func rejectsDeleteOfNonexistentFile() {
        let directory = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let guardUnderTest = PathGuard(root: directory)
        let target = directory.appendingPathComponent("nope.txt")
        let result = guardUnderTest.checkTarget(target, for: .delete)
        #expect(throws: PathViolation.self) { try result.get() }
        if case .failure(let violation) = result {
            #expect(violation.message.lowercased().contains("non-existent"))
        }
    }

    @Test func rejectsDeleteOfDirectory() {
        let directory = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let guardUnderTest = PathGuard(root: directory)
        let result = guardUnderTest.checkTarget(directory, for: .delete)
        #expect(throws: PathViolation.self) { try result.get() }
        if case .failure(let violation) = result {
            #expect(violation.message.lowercased().contains("regular file"))
        }
    }

    @Test(arguments: [FileOperation.read, .write, .edit])
    func acceptsRegularFileForEveryOperation(operation: FileOperation) throws {
        let directory = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let file = directory.appendingPathComponent("ok.txt")
        try "content".write(to: file, atomically: true, encoding: .utf8)

        let guardUnderTest = PathGuard(root: directory)
        let resolved = try guardUnderTest.validate(file.path, for: operation).get()
        #expect(resolved.lastPathComponent == "ok.txt")
    }

    // MARK: Plain lookup

    @Test func resolvesDotDotInsideTheRoot() throws {
        let workspace = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        try FileManager.default.createDirectory(
            at: workspace.appendingPathComponent("sub", isDirectory: true), withIntermediateDirectories: true)
        let guardUnderTest = PathGuard(root: workspace, workspaceRoot: workspace)

        let resolved = try guardUnderTest.validatePath("sub/../file.txt").get()

        #expect(resolved.path.hasSuffix("/\(Self.uniqueName(workspace))/file.txt"))
    }

    @Test func saysPlainlyThatDotDotOutOfTheRootIsOutside() throws {
        let workspace = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let guardUnderTest = PathGuard(root: workspace, workspaceRoot: workspace)

        let violation = try #require(throws: PathViolation.self) { try guardUnderTest.validatePath("../x.txt").get() }

        #expect(violation.message.contains("outside the root"))
    }

    @Test func followsALinkAsTheSystemDoes() throws {
        let workspace = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let target = workspace.appendingPathComponent("target.txt")
        try "content".write(to: target, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(
            at: workspace.appendingPathComponent("link.txt"), withDestinationURL: target)
        let guardUnderTest = PathGuard(root: workspace, workspaceRoot: workspace)

        let resolved = try guardUnderTest.validatePath("link.txt").get()

        #expect(resolved.lastPathComponent == "target.txt")
    }

    @Test func asksNothingOfTheModeBitsOfAFile() throws {
        let directory = TestSupport.makeTemporaryDirectory(named: "PathGuardTests")
        let file = directory.appendingPathComponent("readonly.txt")
        try "content".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }
        let guardUnderTest = PathGuard(root: directory)

        let result = guardUnderTest.checkTarget(file, for: .edit)

        #expect((try? result.get()) != nil)
    }
}
