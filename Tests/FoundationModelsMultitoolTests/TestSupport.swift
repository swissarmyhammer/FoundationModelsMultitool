import Darwin
import Foundation
import FoundationModels
import Testing

@testable import FoundationModelsMultitool

/// Shared scaffolding for the suites of this test target.
///
/// Collects the helpers those suites share, thus one implementation governs
/// the behavior each suite depends on. Each suite calls into this namespace
/// with its own arguments, and no suite carries a near-identical copy.
///
/// `TestScratch` (see `Fixtures/ShellStoreFixtures.swift`) owns each
/// temporary directory, and removes it when the test ends. A suite that holds
/// a `TestScratch` as a stored property calls it directly. A suite whose
/// helpers are `static` calls `makeTemporaryDirectory` instead, under the
/// `ownsTemporaryDirectories` trait. The URL that `makeTemporaryDirectory`
/// returns keeps the unresolved `/var` spelling, which is the form the
/// canonicalization checks through `canonicalDirectory` start from.
enum TestSupport {
    /// The name infix an atomic writer gives to its staging files.
    ///
    /// `temporaryFileLeftovers(in:)` scans for this infix, thus a rename of
    /// the staging pattern changes one constant and no scan.
    private static let stagingFileInfix = ".tmp."

    /// The owner of each directory that a test makes with no
    /// `ownsTemporaryDirectories` trait. That test fails (see
    /// `makeTemporaryDirectory(named:)`), and its directories stay on disk:
    /// this owner is never released.
    private static let unscopedScratch = TestScratch()

    /// Create a fresh, empty temporary directory and return its URL.
    ///
    /// The directory is created in the folder of the test run
    /// (`TestRunFolder.temporary`) with a unique name, thus concurrent tests
    /// never collide. The
    /// `TestScratch.current` of the test owns the directory, thus the
    /// `ownsTemporaryDirectories` trait removes it when the test ends, also
    /// when the test throws. A call from a test that no such trait holds
    /// records an issue, because nothing would remove its directory. The
    /// `named` prefix makes the directory identifiable on disk as belonging
    /// to a particular suite.
    ///
    /// - Parameter name: a human-readable prefix, typically the name of the
    ///   calling suite, prepended to the unique directory name.
    /// - Returns: the URL of the freshly created temporary directory.
    static func makeTemporaryDirectory(named name: String) -> URL {
        let base = currentScratch().own(TestScratch.uniqueTemporaryPath(prefix: name))
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// The `TestScratch` of the test that runs now.
    ///
    /// - Returns: `TestScratch.current`, or ``unscopedScratch`` after an
    ///   issue when no `ownsTemporaryDirectories` trait holds the test.
    private static func currentScratch() -> TestScratch {
        guard let scratch = TestScratch.current.get() else {
            Issue.record(
                "a test made a temporary directory with no owner: put the ownsTemporaryDirectories trait on its suite")
            return unscopedScratch
        }
        return scratch
    }

    /// The `realpath`-canonicalized form of an existing directory URL.
    ///
    /// A file operation that reports a path canonicalizes it with `realpath`,
    /// which resolves the firmlink that makes the `/var` prefix of the
    /// process temporary directory read back as `/private/var`. A suite that
    /// compares a path an operation *reports* against one it *builds* from
    /// the temporary root must canonicalize that root first. Without that
    /// step the two spell the same file differently.
    ///
    /// - Parameter url: an existing directory URL.
    /// - Returns: the canonicalized URL, or `url` when it cannot be resolved.
    static func canonicalDirectory(_ url: URL) -> URL {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        return url.path.withCString { path in
            guard let resolved = realpath(path, &buffer) else { return url }
            return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
        }
    }

    /// Create a fresh temporary directory and return its canonical URL.
    ///
    /// The composition of `makeTemporaryDirectory(named:)` and
    /// `canonicalDirectory(_:)`: the directory a suite roots a session in when
    /// it compares the paths the verbs report against paths it builds itself.
    ///
    /// - Parameter name: a human-readable prefix, typically the name of the
    ///   calling suite, prepended to the unique directory name.
    /// - Returns: the canonicalized URL of the freshly created directory.
    static func makeCanonicalTemporaryDirectory(named name: String) -> URL {
        canonicalDirectory(makeTemporaryDirectory(named: name))
    }

    /// Whether `candidate` resolves to a path *contained within* `root` — the
    /// root itself, or a genuine descendant of it — rather than merely
    /// sharing the string prefix of the root.
    ///
    /// Both URLs are standardized (collapsing `.` / `..` components), then
    /// `PathContainment` decides on whole path components. The component
    /// comparison is what rejects a *sibling* that shares the prefix of the
    /// root: for root `/tmp/test`, `/tmp/test/a` is contained but
    /// `/tmp/test-evil` is not — a bare `hasPrefix(root)` would wrongly admit
    /// the latter. A suite that must keep a path inside a root routes the
    /// check through here, thus the check and the package guards agree.
    ///
    /// - Parameters:
    ///   - candidate: the path to test for containment.
    ///   - root: the directory `candidate` must stay within.
    /// - Returns: `true` when `candidate` is `root` or a descendant of it,
    ///   and `false` in each other case.
    static func path(candidate: URL, isContainedBy root: URL) -> Bool {
        PathContainment.path(
            candidate.standardizedFileURL.path,
            isContainedBy: root.standardizedFileURL.path)
    }

    /// The absolute path of `name` directly under `root`, without creating it.
    ///
    /// - Parameters:
    ///   - name: the file name within `root`.
    ///   - root: the directory to resolve `name` against.
    /// - Returns: the resolved absolute path.
    // The ported suites of tasks ^bhgtf8t, ^7r99xf5, and ^vb4dvzp call this helper.
    // periphery:ignore
    static func path(_ name: String, in root: URL) -> String {
        root.appendingPathComponent(name, isDirectory: false).path
    }

    /// Put one UTF-8 file under a directory before a test runs.
    ///
    /// - Parameters:
    ///   - name: the file name within `root`.
    ///   - contents: the file's UTF-8 content.
    ///   - root: the directory to put the file in.
    /// - Returns: the absolute path of the seeded file.
    /// - Throws: an error when the file cannot be written.
    @discardableResult
    static func seed(_ name: String, contents: String, in root: URL) throws -> String {
        let seeded = path(name, in: root)
        try Data(contents.utf8).write(to: URL(fileURLWithPath: seeded))
        return seeded
    }

    /// Read the raw on-disk bytes of a file.
    ///
    /// Each file suite that compares a committed file against expected bytes
    /// reads it here, thus one implementation reads the disk and no suite
    /// carries a near-identical copy.
    ///
    /// - Parameter path: the absolute path to read.
    /// - Returns: the file's bytes.
    /// - Throws: an error when the file cannot be read.
    static func readBytes(at path: String) throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: path))
    }

    /// The on-disk bytes of a file, decoded as UTF-8 text.
    ///
    /// A suite that asserts a file is absent, or holds given text, reads it
    /// here: the read goes through `readBytes(at:)`, and a file that is not
    /// there answers `nil` rather than throwing.
    ///
    /// - Parameter path: the absolute path to read.
    /// - Returns: the file's text, or `nil` when the file cannot be read or
    ///   is not UTF-8.
    static func text(at path: String) -> String? {
        (try? readBytes(at: path)).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// The POSIX permission bits (`mode & 0o777`) of a path.
    ///
    /// - Parameter path: the absolute path to inspect.
    /// - Returns: the permission bits, or `nil` when the attributes are
    ///   unreadable.
    static func permissionBits(_ path: String) -> Int? {
        try? FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
    }

    /// Sets one flag of a file or a folder, or clears all its flags.
    ///
    /// - Parameters:
    ///   - flag: the flag, for example `UF_IMMUTABLE`.
    ///   - path: the path of the file or the folder.
    ///   - isSet: `true` to set the flag, `false` to clear the flags.
    /// - Returns: `true` when the flag change succeeded.
    private static func setFlag(_ flag: Int32, on path: String, to isSet: Bool) -> Bool {
        chflags(path, isSet ? UInt32(flag) : 0) == 0
    }

    /// Set or clear the user-immutable (`UF_IMMUTABLE`) flag on a file.
    ///
    /// A file locked immutable makes a later `removeItem` — or a `rename`
    /// *onto* it — fail with `EPERM`, while its mode bits and the
    /// writability of its parent directory stay untouched. Thus a permission
    /// preflight on the file still passes, a staged write still lands in the
    /// parent directory, and the failure shows only when an operation commits
    /// or unlinks. That is how a test provokes a late failure without an
    /// early rejection. The owner can toggle the user flag without root.
    ///
    /// - Parameters:
    ///   - path: the file to lock or unlock.
    ///   - immutable: `true` to lock, `false` to unlock.
    /// - Returns: `true` when the flag change succeeded.
    // The ported suites of tasks ^bhgtf8t and ^7r99xf5 call this helper.
    // periphery:ignore
    @discardableResult
    static func setImmutable(_ path: String, to immutable: Bool) -> Bool {
        setFlag(UF_IMMUTABLE, on: path, to: immutable)
    }

    /// Sets or clears the user append-only flag (`UF_APPEND`) of a folder.
    ///
    /// The folder then permits a new file, and it refuses the rename and the
    /// removal of a file in it. Thus a write makes its temporary file, cannot
    /// commit it, and cannot remove it.
    ///
    /// - Parameters:
    ///   - directory: the folder.
    ///   - isAppendOnly: `true` to set the flag, `false` to clear it.
    /// - Returns: `true` when the flag change succeeded.
    @discardableResult
    static func setAppendOnly(_ directory: URL, to isAppendOnly: Bool) -> Bool {
        setFlag(UF_APPEND, on: directory.path, to: isAppendOnly)
    }

    /// Clears the flags of each leftover temporary file, thus the cleanup of a
    /// test can remove it.
    ///
    /// - Parameter directory: the directory of the files.
    static func unlockTemporaryFileLeftovers(in directory: URL) {
        for name in temporaryFileLeftovers(in: directory) { setImmutable(path(name, in: directory), to: false) }
    }

    /// The names of directory entries whose name marks them as a leftover
    /// temporary file.
    ///
    /// Scans `directory` for entries whose name contains the staging infix an
    /// atomic writer uses, thus a test can assert that an atomic write or a
    /// staged multi-file commit left nothing behind on a failure.
    ///
    /// - Parameter directory: the directory URL to scan.
    /// - Returns: the names of any temporary-file leftovers.
    // The ported suites of tasks ^bhgtf8t, ^p238zzp, and ^v5xap97 call this helper.
    // periphery:ignore
    static func temporaryFileLeftovers(in directory: URL) -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.contains(stagingFileInfix) }
    }

    /// The tagged lines (`N:HH|text`) of `content` over the 1-based closed line
    /// range, rejoined as one block.
    ///
    /// This is the shape a caller sends when it copies a run of lines out of a
    /// read and pastes them straight into `find`, thus the fixture is built the
    /// way the tool renders rather than written by hand. The hashline suite and
    /// the edit-engine suite both send that shape, thus one implementation
    /// builds it and no suite carries a near-identical copy.
    ///
    /// - Parameters:
    ///   - lines: the 1-based closed line range to lift.
    ///   - content: the content to tag.
    /// - Returns: the tagged lines, joined by a line feed.
    static func taggedBlock(forLines lines: ClosedRange<Int>, in content: String) -> String {
        let tagged = Hashline.taggedLines(of: content)
        return tagged[(lines.lowerBound - 1)...(lines.upperBound - 1)].joined(separator: "\n")
    }

    /// The count of attempts of one sample snippet that a suite gives as the
    /// host: the library has no default count.
    ///
    /// The source is the count that the library had before
    /// (`SampleSnippetConfig.defaultAttemptLimit`, commit e0d7f78c): the
    /// scripts and texts of these suites were written with it.
    static let sampleAttemptLimit = 3

    /// The number of lines on each side of a diff that is too large to align
    /// line by line: its square, 1 002 001 pairs, is past the one million
    /// cells of the table of `LineDiff`.
    static let coarseDiffLineCount = 1001

    /// Two sides of a diff with ``coarseDiffLineCount`` lines each and no
    /// line in common, thus `LineDiff` shows the region as a whole
    /// replacement.
    ///
    /// The line suite, the patch suite and the edit-engine suite each need
    /// that shape, thus one implementation builds it.
    static let coarseDiffSides: (old: [String], new: [String]) = (
        (1...coarseDiffLineCount).map { "old line \($0)" }, (1...coarseDiffLineCount).map { "new line \($0)" }
    )

    /// The property names of `content`, in the order `content` holds them,
    /// or `nil` when `content` is not a structure.
    ///
    /// A suite that pins the keys of a tool payload, or the fields of an
    /// encoded result, reads them here, thus one implementation reads the
    /// structure and no suite carries a near-identical copy. A `@Generable`
    /// result and a `GeneratedContent` payload both fit the parameter.
    ///
    /// - Parameter content: the content to read.
    /// - Returns: the property names in order, or `nil` for a value that is
    ///   not a structure.
    static func propertyNames(of content: some ConvertibleToGeneratedContent) -> [String]? {
        guard case .structure(_, let orderedKeys) = content.generatedContent.kind else { return nil }
        return orderedKeys
    }
}
