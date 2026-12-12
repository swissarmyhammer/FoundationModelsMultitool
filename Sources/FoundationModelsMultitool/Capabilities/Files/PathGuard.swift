// `PathGuard` — the plain path lookup of the files capability.
//
// Each file verb routes its raw path argument through this type before it
// touches the disk. The guard answers three plain questions: where does the
// path lead (a relative path starts at `root`, and `.` and `..` resolve), is
// the place in `root` or in one of the additional roots, and is the target
// what the verb needs (it is there, or its folder is there). Nothing else is
// checked: the system and the OS sandbox own every other question, such as
// permissions, links, and the length of a path, and a system call that fails
// gives its own plain error.
//
// A rejected path stays IN BAND. Every entry point returns a `Result`:
// `.success` with the resolved absolute URL, or `.failure` with a
// `PathViolation` that carries a corrective message. Nothing here throws. The
// model reads the message and corrects the path inside the same answer. A
// thrown error would end the answer instead.

import Darwin
import Foundation

/// A rejected path lookup, which carries the corrective message the model
/// reads.
///
/// The lookup follows the *return-don't-throw* pattern: a violation comes
/// back as a `Result` failure, never raised, thus a language model can read
/// the message and correct the path within the same answer. The type
/// conforms to `Error` only so it can be a `Result` failure — no code throws
/// it.
struct PathViolation: Error, Equatable, Sendable, CustomStringConvertible {
    /// The corrective message that says why the lookup rejected the path.
    let message: String

    /// Creates a violation that carries a corrective message.
    ///
    /// - Parameter message: the human-readable corrective message.
    init(_ message: String) {
        self.message = message
    }

    /// The violation's textual representation, which is its corrective ``message``.
    var description: String { message }
}

/// The kind of file access a path is looked up for.
///
/// Selects which target rule ``PathGuard/checkTarget(_:for:)`` applies.
enum FileOperation: Sendable {
    /// Reading a file's contents.
    case read
    /// Writing or creating a file.
    case write
    /// Modifying an existing file.
    case edit
    /// Creating or traversing a directory.
    case directory
    /// Deleting an existing file.
    case delete
}

/// Looks up filesystem paths for the file operations.
///
/// Every entry point returns a `Result`: `.success` with the resolved
/// absolute ``Foundation/URL`` to operate on, or `.failure` with a
/// ``PathViolation`` that carries a corrective message. Nothing here throws.
///
/// Relative paths resolve against ``root`` — the session working directory —
/// never against the process current directory, because the host can run
/// with an unrelated current directory while it serves multiple sessions.
struct PathGuard: Sendable {
    /// How ``validatePath(_:absentFolders:)`` treats a path whose parent
    /// folder is absent from the disk.
    ///
    /// The file verbs use ``refused``: a file verb cannot use a folder that
    /// is not there. The git verbs use ``accepted``: they read a file at an
    /// older ref, and a later commit can have removed its folders.
    enum AbsentFolderRule: Sendable {
        /// The guard refuses the path with the "Parent directory does not
        /// exist" correction.
        case refused
        /// The guard accepts the path.
        case accepted
    }

    /// The session working directory relative paths resolve against.
    ///
    /// Never the process current directory: the host process can run with an
    /// unrelated current directory (for example `/`) while a single process
    /// serves multiple session roots.
    let root: URL

    /// The optional primary root a looked-up path must be in.
    ///
    /// When non-`nil`, a path must be in this directory, or in one of
    /// ``additionalWorkspaceRoots``. When both this and
    /// ``additionalWorkspaceRoots`` are empty, the guard says nothing about
    /// where a path is.
    let workspaceRoot: URL?

    /// Extra roots a looked-up path may be in instead of ``workspaceRoot``.
    ///
    /// A path is valid if it is in `workspaceRoot` *or* in a root in this
    /// set. This set never affects relative-path resolution: a relative
    /// `path` always resolves against ``root`` only.
    let additionalWorkspaceRoots: Set<URL>

    /// The form of a path in a corrective message.
    enum PathForm: Sendable {
        /// The path as the caller gave it, or the absolute path.
        case absolute
        /// The path relative to ``PathGuard/root`` for a location in it, else
        /// the absolute path.
        case relativeToRoot
    }

    /// The form of a path in each corrective message of the session.
    ///
    /// The verbs of the model use ``PathForm/absolute``. The `files` GraphQL
    /// endpoint uses ``PathForm/relativeToRoot``, because a client must not see
    /// where the session folder is on the disk.
    var pathForm = PathForm.absolute

    /// The corrective-message prefix reported when a parent directory is missing.
    ///
    /// The offending parent path goes after one space.
    private static let parentDirectoryMissingMessage = "Parent directory does not exist:"

    /// Creates a guard rooted at a session working directory.
    ///
    /// - Parameters:
    ///   - root: the session working directory relative paths resolve
    ///     against. Relative paths always resolve against this root alone,
    ///     never against ``workspaceRoot`` or `additionalWorkspaceRoots`.
    ///   - workspaceRoot: the optional primary root a path must be in; `nil`
    ///     (the default) says nothing about where a path is unless
    ///     `additionalWorkspaceRoots` is non-empty.
    ///   - additionalWorkspaceRoots: extra roots a path may be in instead of
    ///     `workspaceRoot`; defaults to empty.
    init(
        root: URL,
        workspaceRoot: URL? = nil,
        additionalWorkspaceRoots: Set<URL> = []
    ) {
        self.root = root
        self.workspaceRoot = workspaceRoot
        self.additionalWorkspaceRoots = additionalWorkspaceRoots
    }

    // MARK: The paths of a message

    /// The path of a location that the reader of a message sees.
    ///
    /// - Parameter url: the location.
    /// - Returns: the path, in the form of ``pathForm``.
    func shownPath(of url: URL) -> String {
        shownPath(url.path)
    }

    /// The form of a path that the reader of a message sees.
    ///
    /// - Parameter path: the absolute path of a location, or the path that a
    ///   caller gave.
    /// - Returns: the path, in the form of ``pathForm``.
    func shownPath(_ path: String) -> String {
        guard pathForm == .relativeToRoot, path.hasPrefix("/"), let relative = relativePath(ofAbsolute: path) else {
            return path
        }
        return relative.isEmpty ? Self.rootRelativePath : relative
    }

    /// The path of ``root`` relative to itself, in a message.
    private static let rootRelativePath = "."

    /// The path of a location relative to ``root``.
    ///
    /// - Parameter path: the absolute path of the location.
    /// - Returns: the relative path, empty for the root, or `nil` for a
    ///   location that is not in the root.
    func relativePath(ofAbsolute path: String) -> String? {
        [FileWalker.canonicalDirectory(root).path, root.standardizedFileURL.path, root.path].lazy
            .compactMap { base in FileWalker.relativePath(ofAbsolute: path, under: base) }
            .first
    }

    // MARK: Path lookup

    /// Look a path up and, on success, check the target for an operation.
    ///
    /// Runs ``validatePath(_:absentFolders:)`` then ``checkTarget(_:for:)``,
    /// and returns the first violation found or the resolved absolute URL.
    ///
    /// - Parameters:
    ///   - path: the raw path string (absolute or relative to ``root``).
    ///   - operation: the operation whose target rule to apply.
    ///   - absentFolders: what to do with a target whose parent folder is
    ///     absent; ``AbsentFolderRule/refused`` (the default) refuses it.
    /// - Returns: `.success` with the resolved absolute URL, or `.failure`
    ///   with a corrective ``PathViolation``.
    func validate(
        _ path: String,
        for operation: FileOperation,
        absentFolders: AbsentFolderRule = .refused
    ) -> Result<URL, PathViolation> {
        validatePath(path, absentFolders: absentFolders).flatMap { url in
            checkTarget(url, for: operation).map { url }
        }
    }

    /// Look a path string up, and return the resolved absolute URL to operate on.
    ///
    /// Performs, in order: the empty check, the resolution of a relative path
    /// against ``root`` (with `.` and `..` resolved), the canonicalization
    /// that the system gives, and the check that the place is in a root.
    ///
    /// For an existing path the result is the resolved canonical URL. For a
    /// not-yet-created target whose parent exists the result is the resolved
    /// (uncanonicalized) absolute URL, thus a write can create it. A target
    /// whose parent is absent gets the same result when `absentFolders` is
    /// ``AbsentFolderRule/accepted``.
    ///
    /// - Parameters:
    ///   - path: the raw path string (absolute or relative to ``root``).
    ///   - absentFolders: what to do with a target whose parent folder is
    ///     absent; ``AbsentFolderRule/refused`` (the default) refuses it.
    /// - Returns: `.success` with the resolved absolute URL, or `.failure`
    ///   with a corrective ``PathViolation``.
    func validatePath(_ path: String, absentFolders: AbsentFolderRule = .refused) -> Result<URL, PathViolation> {
        if let violation = Self.emptyViolation(path) { return .failure(violation) }
        let location = Self.resolvingDots(absolutePath(of: path))
        return handleCanonicalizeResult(location, absentFolders: absentFolders).flatMap { resolved in
            enforceRoots(location: location, resolved: resolved).map { URL(fileURLWithPath: resolved) }
        }
    }

    /// Look up the location of a symlink itself, never its target, or
    /// answer `nil` when the path is not a symlink.
    ///
    /// ``validatePath(_:absentFolders:)`` resolves a symlink to its target. A
    /// verb that removes the link itself needs the location of the link. Thus
    /// this method runs ``validatePath(_:absentFolders:)`` on the path, then
    /// the lookup of the parent folder for a ``FileOperation/directory``, and
    /// puts the name of the link after the canonical parent. The check uses
    /// `lstat` on the path without its trailing slashes, thus `link/` names
    /// the link and not its target.
    ///
    /// - Parameter path: the raw path string (absolute or relative to ``root``).
    /// - Returns: `nil` when the path is not a symlink; otherwise `.success`
    ///   with the location of the link, or `.failure` with a corrective
    ///   ``PathViolation``.
    func validateSymlinkLocation(_ path: String) -> Result<URL, PathViolation>? {
        let linkPath = Self.trimmingTrailingSlashes(absolutePath(of: path))
        guard isSymlink(linkPath), let parent = Self.parentPath(linkPath) else { return nil }
        let name = URL(fileURLWithPath: linkPath).lastPathComponent
        return validatePath(path)
            .flatMap { _ in validate(parent, for: .directory) }
            .map { $0.appendingPathComponent(name, isDirectory: false) }
    }

    /// The absolute form of a raw path: an absolute path stays as it is, and
    /// a relative path joins ``root``.
    ///
    /// A question to the host about the read of a file gives this form
    /// (``FileReadAccess``).
    ///
    /// - Parameter path: the raw path string (absolute or relative to ``root``).
    /// - Returns: the absolute path, not canonicalized.
    func absolutePath(of path: String) -> String {
        path.hasPrefix("/") ? path : Self.join(root.path, path)
    }

    /// A `.success` with the canonical path, or the errno-mapped canonicalization violation.
    ///
    /// Splits the ``CanonicalizeOutcome`` of ``canonicalize(_:)`` into a
    /// `Result`: a resolved path succeeds; a failure goes by its POSIX
    /// `errno` through ``canonicalizeFailureViolation(_:resolvedPath:absentFolders:)``.
    /// The `ENOENT` case is not itself a violation — a not-yet-created
    /// target with an existing parent (or, under
    /// ``AbsentFolderRule/accepted``, an absent parent) yields the
    /// uncanonicalized `resolvedPath`.
    ///
    /// - Parameters:
    ///   - resolvedPath: the resolved absolute path to canonicalize.
    ///   - absentFolders: what to do with a target whose parent is absent.
    /// - Returns: `.success` with the path to operate on, or `.failure` with
    ///   a corrective ``PathViolation``.
    private func handleCanonicalizeResult(
        _ resolvedPath: String,
        absentFolders: AbsentFolderRule
    ) -> Result<String, PathViolation> {
        switch Self.canonicalize(resolvedPath) {
        case .resolved(let canonical):
            return .success(canonical)
        case .failed(let errorNumber):
            return canonicalizeFailureViolation(errorNumber, resolvedPath: resolvedPath, absentFolders: absentFolders)
        }
    }

    /// Map a `realpath` `errno` to a canonicalization outcome for `resolvedPath`.
    ///
    /// `ENOENT` (path does not exist) is acceptable for a not-yet-created
    /// write target as long as the parent directory exists, thus it yields
    /// the uncanonicalized `resolvedPath`; every other `errno` becomes a
    /// corrective violation that carries the plain text of the system.
    /// Under ``AbsentFolderRule/accepted``, `ENOENT` is acceptable also when
    /// the parent is absent.
    ///
    /// - Parameters:
    ///   - errorNumber: the POSIX `errno` from the failed `realpath`.
    ///   - resolvedPath: the resolved absolute path that failed to canonicalize.
    ///   - absentFolders: what to do with a target whose parent is absent.
    /// - Returns: `.success` with `resolvedPath` for an acceptable `ENOENT`,
    ///   or `.failure` with a corrective ``PathViolation``.
    private func canonicalizeFailureViolation(
        _ errorNumber: Int32,
        resolvedPath: String,
        absentFolders: AbsentFolderRule
    ) -> Result<String, PathViolation> {
        guard errorNumber == ENOENT else {
            return .failure(
                PathViolation(
                    "Failed to resolve path '\(shownPath(resolvedPath))': \(String(cString: strerror(errorNumber)))")
            )
        }
        switch absentFolders {
        case .refused:
            return parentDirectoryMissing(resolvedPath).map { resolvedPath }
        case .accepted:
            return .success(resolvedPath)
        }
    }

    /// Each configured root: ``workspaceRoot`` (if set) followed by
    /// ``additionalWorkspaceRoots`` in a stable order.
    ///
    /// The primary root goes first — it is the root a single-root caller (and
    /// each error message) names first — followed by the additional roots
    /// sorted by path. Thus error messages and iteration order never depend
    /// on `Set`'s unspecified enumeration order.
    var allWorkspaceRoots: [URL] {
        var roots: [URL] = []
        if let workspaceRoot { roots.append(workspaceRoot) }
        roots.append(contentsOf: additionalWorkspaceRoots.sorted { $0.path < $1.path })
        return roots
    }

    /// A `.failure` when `path`'s parent directory does not exist, else `.success`.
    ///
    /// - Parameter path: the path whose parent directory to check.
    /// - Returns: `.success` when the parent exists (or there is no parent),
    ///   or `.failure` with a corrective ``PathViolation``.
    private func parentDirectoryMissing(_ path: String) -> Result<Void, PathViolation> {
        if let parent = Self.parentPath(path), !fileExists(parent) {
            return .failure(PathViolation("\(Self.parentDirectoryMissingMessage) \(shownPath(parent))"))
        }
        return .success(())
    }

    // MARK: Target checks

    /// Check that a resolved path is the kind of target an operation needs.
    ///
    /// The checks are about what is there, never about who may touch it: the
    /// system call that follows says plainly when it fails.
    ///
    /// - `read`: an existing path must be a regular file.
    /// - `write`: a nonexistent target's parent directory must exist.
    /// - `edit`: the file must exist.
    /// - `directory`: an existing path must be a directory.
    /// - `delete`: the path must be an existing regular file.
    ///
    /// - Parameters:
    ///   - url: the resolved absolute URL (from ``validatePath(_:absentFolders:)``).
    ///   - operation: the operation whose target rule to apply.
    /// - Returns: `.success` when the target fits, or `.failure` with a
    ///   corrective ``PathViolation``.
    func checkTarget(_ url: URL, for operation: FileOperation) -> Result<Void, PathViolation> {
        let path = url.path
        switch operation {
        case .read:
            return checkReadTarget(path)
        case .write:
            return fileExists(path) ? .success(()) : parentDirectoryMissing(path)
        case .edit:
            return fileExists(path) ? .success(()) : .failure(nonexistentFileViolation(operation: "edit", path: path))
        case .directory:
            return checkDirectoryTarget(path)
        case .delete:
            return checkDeleteTarget(path)
        }
    }

    /// Check that a path may be read: an existing path must be a regular file.
    ///
    /// A nonexistent path succeeds (the read says it is not there).
    ///
    /// - Parameter path: the resolved path to check.
    /// - Returns: `.success` when a regular file (or nonexistent), or
    ///   `.failure` with a corrective ``PathViolation``.
    private func checkReadTarget(_ path: String) -> Result<Void, PathViolation> {
        guard fileExists(path) else { return .success(()) }
        guard let mode = Self.fileMode(path) else {
            return .failure(PathViolation("Failed to get file metadata: \(shownPath(path))"))
        }
        if (mode & S_IFMT) != S_IFREG {
            return .failure(PathViolation("Path is not a regular file: \(shownPath(path))"))
        }
        return .success(())
    }

    /// Check that a path may be used as a directory: if it exists, it must be one.
    ///
    /// A nonexistent path succeeds. An existing path that is not a directory
    /// (or cannot be stat-ed) is rejected.
    ///
    /// - Parameter path: the resolved path to check.
    /// - Returns: `.success` when a directory (or nonexistent), or
    ///   `.failure` with a corrective ``PathViolation``.
    private func checkDirectoryTarget(_ path: String) -> Result<Void, PathViolation> {
        if fileExists(path), (Self.fileMode(path).map { ($0 & S_IFMT) != S_IFDIR }) ?? true {
            return .failure(PathViolation("Path exists but is not a directory: \(shownPath(path))"))
        }
        return .success(())
    }

    /// Check that a path may be deleted: an existing regular file.
    ///
    /// A deletion needs no new access kind for a move/rename — the caller
    /// validates the source with `delete` and the destination with `write`.
    ///
    /// - Parameter path: the resolved path to check.
    /// - Returns: `.success` when deletable, or `.failure` with a corrective
    ///   ``PathViolation``.
    private func checkDeleteTarget(_ path: String) -> Result<Void, PathViolation> {
        guard fileExists(path) else {
            return .failure(nonexistentFileViolation(operation: "delete", path: path))
        }
        guard let mode = Self.fileMode(path), (mode & S_IFMT) == S_IFREG else {
            return .failure(PathViolation("Cannot delete non-regular file: \(shownPath(path))"))
        }
        return .success(())
    }

    // MARK: The roots

    /// Check that a place is in at least one root, when a root is configured.
    ///
    /// A no-op that returns `.success` when ``allWorkspaceRoots`` is empty.
    /// Each root and the place itself compare by whole path components, thus
    /// `/foo/bar` is in `/foo` but `/foobar` is not. The place counts as in a
    /// root when its requested location, or its real location (which the
    /// system gives, and which differs for a firmlink such as `/var`), is in
    /// the root, in the requested or in the real form of the root. A
    /// rejection names each root that was in scope, thus it stays actionable
    /// with more than one configured.
    ///
    /// - Parameters:
    ///   - location: the requested location, absolute, with `.` and `..`
    ///     resolved.
    ///   - resolved: the resolved path to operate on.
    /// - Returns: `.success` when the place is in a root (or no root is
    ///   configured), or `.failure` with the plain message that names each
    ///   root.
    private func enforceRoots(location: String, resolved: String) -> Result<Void, PathViolation> {
        let roots = allWorkspaceRoots
        guard !roots.isEmpty else { return .success(()) }
        let reconstructed = (try? reconstructViaExistingParent(location).get()).map { [$0] } ?? []
        let placeForms = [location, resolved] + reconstructed
        let rootForms = roots.flatMap { Self.forms(ofRoot: $0.path) }
        let inRoot = placeForms.contains { place in
            rootForms.contains { PathContainment.path(place, isContainedBy: $0) }
        }
        guard !inRoot else { return .success(()) }
        let shownRoots = roots.map { shownPath(Self.canonicalPath($0.path) ?? $0.path) }
        return .failure(
            PathViolation(
                "The path is outside the root: \(shownPath(location)) "
                    + "(roots: \(shownRoots.joined(separator: ", ")))"))
    }

    /// The forms of a root to compare a place with: the root with `.` and `..`
    /// resolved, and the real location of the root when the system gives one.
    ///
    /// - Parameter root: the path of the root.
    /// - Returns: the forms of the root.
    private static func forms(ofRoot root: String) -> [String] {
        [resolvingDots(root)] + (canonicalPath(root).map { [$0] } ?? [])
    }

    /// Reconstruct a nonexistent path against its deepest existing parent's canonical path.
    ///
    /// Walks up the ancestors of `path` to the first that exists,
    /// canonicalizes it, and rejoins the remaining components. Thus a place
    /// that does not exist yet still has a real location to compare.
    private func reconstructViaExistingParent(_ path: String) -> Result<String, PathViolation> {
        var current = path
        while let parent = Self.parentPath(current) {
            if fileExists(parent) {
                guard let canonical = Self.canonicalPath(parent) else {
                    return .failure(PathViolation("Failed to resolve parent directory: \(shownPath(parent))"))
                }
                return .success(Self.rejoinRemainder(of: path, below: parent, onto: canonical))
            }
            current = parent
        }
        return .failure(PathViolation("Path has no existing parent directory: \(shownPath(path))"))
    }

    /// Rejoin the path components below `originalParent` onto its canonical form.
    ///
    /// `path` and `originalParent` share each component up to
    /// `originalParent`. This appends the remaining components of `path`
    /// onto `canonicalParent`, thus the result is `canonicalParent` itself
    /// when `path` and `originalParent` are the same directory.
    ///
    /// - Parameters:
    ///   - path: the original (possibly nonexistent) path in resolution.
    ///   - originalParent: the ancestor of `path` that was canonicalized.
    ///   - canonicalParent: the real absolute path of `originalParent`.
    /// - Returns: `canonicalParent` with the remaining components of `path` appended.
    private static func rejoinRemainder(of path: String, below originalParent: String, onto canonicalParent: String)
        -> String
    {
        let remainder = PathContainment.components(of: path)
            .dropFirst(PathContainment.components(of: originalParent).count)
        return remainder.isEmpty ? canonicalParent : join(canonicalParent, remainder.joined(separator: "/"))
    }

    // MARK: Filesystem probes

    /// Whether a path exists, following symlinks (matching the Rust `Path::exists`).
    private func fileExists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    /// Whether a path is itself a symlink, without following it (via `lstat`).
    private func isSymlink(_ path: String) -> Bool {
        var status = stat()
        return lstat(path, &status) == 0 && (status.st_mode & S_IFMT) == S_IFLNK
    }

    // MARK: Static helpers

    /// The `st_mode` of a path, following symlinks, or `nil` if it cannot be stat-ed.
    private static func fileMode(_ path: String) -> mode_t? {
        var status = stat()
        guard stat(path, &status) == 0 else { return nil }
        return status.st_mode
    }

    /// The outcome of canonicalizing a path via `realpath`.
    ///
    /// Distinct from `Result` because the failure payload is a POSIX
    /// `errno` (an `Int32`), which does not conform to `Error`.
    private enum CanonicalizeOutcome {
        /// The real absolute path, with symlinks resolved.
        case resolved(String)
        /// The POSIX `errno` from the failed `realpath` (for example `ENOENT`).
        case failed(Int32)
    }

    /// Canonicalize a path via `realpath`, which resolves symlinks and requires existence.
    ///
    /// ``CanonicalizeOutcome/resolved(_:)`` with the real absolute path, or
    /// ``CanonicalizeOutcome/failed(_:)`` with the POSIX `errno` (for
    /// example `ENOENT` when the path does not exist).
    private static func canonicalize(_ path: String) -> CanonicalizeOutcome {
        guard let resolved = realpath(path, nil) else {
            return .failed(errno)
        }
        defer { free(resolved) }
        return .resolved(String(cString: resolved))
    }

    /// The real absolute path of a path that exists, or `nil` when the system gives none.
    private static func canonicalPath(_ path: String) -> String? {
        guard case .resolved(let canonical) = canonicalize(path) else { return nil }
        return canonical
    }

    /// An absolute path with its `.` and `..` components resolved by name.
    ///
    /// - Parameter path: the absolute path.
    /// - Returns: the path without `.` and `..` components.
    private static func resolvingDots(_ path: String) -> String {
        URL(fileURLWithPath: path).standardized.path
    }

    /// The corrective violation that rejects an operation on a nonexistent file.
    ///
    /// Both the `edit` and the `delete` target checks reject a missing file
    /// with the same wording except for the operation verb, thus the exact
    /// phrasing lives in one place. The offending path goes after the colon.
    ///
    /// - Parameters:
    ///   - operation: the verb that names the attempted operation ("edit", "delete").
    ///   - path: the offending path.
    /// - Returns: the corrective ``PathViolation``.
    private func nonexistentFileViolation(operation: String, path: String) -> PathViolation {
        PathViolation("Cannot \(operation) non-existent file: \(shownPath(path))")
    }

    /// An "empty path" violation when a path is blank after trimming, else `nil`.
    ///
    /// Trims Unicode whitespace and newlines before the emptiness test, thus
    /// a path of only spaces or newlines is rejected.
    ///
    /// - Parameter path: the raw path string to check.
    /// - Returns: a corrective ``PathViolation``, or `nil` when non-empty.
    private static func emptyViolation(_ path: String) -> PathViolation? {
        guard path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return PathViolation("File path cannot be empty")
    }

    /// Join a relative path onto an absolute base directory.
    private static func join(_ base: String, _ relative: String) -> String {
        base.hasSuffix("/") ? base + relative : base + "/" + relative
    }

    /// The parent of an absolute path, or `nil` for the filesystem root.
    ///
    /// Trailing slashes trim first (the root stays).
    private static func parentPath(_ path: String) -> String? {
        let trimmed = trimmingTrailingSlashes(path)
        guard trimmed != "/" else { return nil }
        guard let lastSlash = trimmed.lastIndex(of: "/") else { return nil }
        if lastSlash == trimmed.startIndex { return "/" }
        return String(trimmed[trimmed.startIndex..<lastSlash])
    }

    /// A path without its trailing slashes. The filesystem root stays `/`.
    ///
    /// ``parentPath(_:)`` and ``validateSymlinkLocation(_:)`` both read a
    /// path without its trailing slashes, thus the rule lives in one place.
    ///
    /// - Parameter path: the path to trim.
    /// - Returns: the path without its trailing slashes.
    private static func trimmingTrailingSlashes(_ path: String) -> String {
        var trimmed = path
        while trimmed.count > 1 && trimmed.hasSuffix("/") { trimmed.removeLast() }
        return trimmed
    }
}

/// A coded error of a GraphQL endpoint that has a case for a refusal of the
/// guard (``PathViolation``): `PATH_REFUSED`. The `files` endpoint and the
/// `git` endpoint each conform, so the two map a refusal of the guard by one
/// rule (``refusing(_:)``).
protocol PathRefusalCoding: Error {
    /// The error of a path that the caller can correct.
    ///
    /// - Parameter reason: The corrective message of the guard.
    /// - Returns: The error.
    static func pathRefused(reason: String) -> Self
}

extension PathRefusalCoding {
    /// The error of a path that the `PathGuard` refused: `PATH_REFUSED`.
    ///
    /// - Parameter violation: The refusal of the guard.
    /// - Returns: The error.
    static func refusing(_ violation: PathViolation) -> Self {
        pathRefused(reason: violation.correctiveMessage)
    }

    /// Sends a path argument of an endpoint through a path guard, and throws
    /// for each refusal. The folders of the path can be absent: a path can
    /// name a file of the history, or a file that a mutation makes.
    ///
    /// - Parameters:
    ///   - path: The path of the call.
    ///   - pathGuard: The path guard of the capability.
    /// - Returns: The absolute location.
    /// - Throws: The error of ``refusing(_:)`` for a path that the guard
    ///   refuses.
    static func guardedURL(of path: String, by pathGuard: PathGuard) throws -> URL {
        try pathGuard.validatePath(path, absentFolders: .accepted).mapError(refusing).get()
    }
}
