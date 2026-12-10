// `GitContext` — the shared per-session state of the git verbs.
//
// git.md § "Decisions", item 8: `MultiTool.Builder.withGit(root:deniedPaths:)`
// takes its own root, and does not need the `files` capability. `GitContext`
// holds that root and one `PathGuard` with the same rules as `files`. Each path
// argument goes through the guard. The repository is the one that contains the
// root, and the root can be a subfolder of the repository.
//
// The guard also holds the denied paths of the host (`FilesDeniedPaths`, card
// `^n6fen6w`): a repository at the home of the agent holds its secrets record.
// A path argument in a denied path gets the refusal of the guard, and each
// list and each patch of a verb leaves out each file in a denied path
// (``GitContext/isDenied(repositoryPath:in:)``).
//
// git.md § "Decisions", item 10: the libgit2 objects are not `Sendable`, thus
// the context holds the location of the repository and not an open handle.
// Each verb opens, uses, and frees the handle inside one call.
//
// A root that is in no repository does not throw at construction. The
// context holds the correction, and each verb answers it in band, the same
// as a path that `PathGuard` refuses.

import Foundation

/// The shared per-session state the git verbs dispatch against.
///
/// A value: every stored property is immutable and `Sendable`, and the
/// context holds no libgit2 handle. Thus each verb holds its own copy of the
/// same context, and the copies cannot differ.
struct GitContext: Sendable {

    /// The correction that each verb answers when no repository contains the
    /// root.
    private static let notInRepositoryCorrection = "the root is not in a git repository"

    /// The correction that each verb answers when the repository of the root
    /// has no work folder (a bare repository).
    private static let bareRepositoryCorrection = "the git repository of the root has no work folder"

    /// The start of the correction that each verb answers when the repository
    /// of the root cannot be opened. The libgit2 error goes after one space.
    private static let unopenableRepositoryCorrection = "the git repository of the root cannot be opened:"

    /// The session working directory: the boundary and the relative-path base.
    let root: URL

    /// The validator every path argument passes through before a verb runs.
    ///
    /// Built from ``root`` as both the relative-path base and the workspace
    /// boundary, with symlinks refused, and with the denied paths of the
    /// host: the same rules as `FileContext`.
    let pathGuard: PathGuard

    /// The repository that contains ``root``, or the correction that each
    /// verb answers in its place.
    ///
    /// A verb reads it with `Result.resolve(corrective:then:)`, thus a root in
    /// no repository becomes the `correction` of the verb result and not a
    /// thrown error.
    let repository: Result<GitRepositoryLocation, CorrectiveRejection>

    /// Creates a session context rooted at a working directory.
    ///
    /// The initializer finds the repository that contains `root` one time,
    /// with libgit2 (`git_repository_open_ext`, which reads only the folders
    /// from `root` up to the repository). It never throws: a root in no
    /// repository gives a ``repository`` failure.
    ///
    /// - Parameters:
    ///   - root: the session working directory; also the ``pathGuard``
    ///     workspace boundary and relative-path base.
    ///   - deniedPaths: the paths that the ``pathGuard`` refuses, with each
    ///     path below them. No default: a caller that denies nothing gives
    ///     ``FilesDeniedPaths/none``.
    init(root: URL, deniedPaths: FilesDeniedPaths) {
        self.root = root
        self.pathGuard = PathGuard(root: root, workspaceRoot: root, deniedPaths: deniedPaths)
        self.repository = Self.locateRepository(containing: root)
    }

    /// Tells if a denied path of the host holds a file of the repository.
    ///
    /// The guard resolves symbolic links, `.` and `..` parts and the letter
    /// case, the same as for a path argument. A verb calls this for each path
    /// that libgit2 gives, so a list and a patch leave the file out.
    ///
    /// - Parameters:
    ///   - repositoryPath: The path of the file, relative to the work folder,
    ///     as libgit2 gives it.
    ///   - location: The repository of the root.
    /// - Returns: `true` when a denied path is the file or one of its folders.
    func isDenied(repositoryPath: String, in location: GitRepositoryLocation) -> Bool {
        pathGuard.deniedViolation(
            location.workDirectory.appendingPathComponent(repositoryPath, isDirectory: false).path) != nil
    }

    /// Tells if a denied path of the host holds a file below the root.
    ///
    /// - Parameter rootRelativePath: The path of the file, relative to the
    ///   root.
    /// - Returns: `true` when a denied path is the file or one of its folders.
    func isDenied(rootRelativePath: String) -> Bool {
        pathGuard.deniedViolation(root.appendingPathComponent(rootRelativePath, isDirectory: false).path) != nil
    }

    /// Finds the repository that contains `root`.
    ///
    /// The reader of the diffs of the `files` endpoint
    /// (`FilesGraphDiffReader`) calls it too: it needs the repository, and
    /// it has its own path guard.
    ///
    /// - Parameter root: The session working directory.
    /// - Returns: The location of the repository, or the correction for a
    ///   root in no repository, for a bare repository, and for a repository
    ///   that libgit2 cannot open.
    static func locateRepository(
        containing root: URL
    ) -> Result<GitRepositoryLocation, CorrectiveRejection> {
        let workDirectory: URL?
        do {
            workDirectory = try LibGit2Repository(discoveringFrom: root).workDirectory
        } catch where error.isNotFound {
            return .failure(CorrectiveRejection(correctiveMessage: notInRepositoryCorrection))
        } catch {
            return .failure(CorrectiveRejection(correctiveMessage: "\(unopenableRepositoryCorrection) \(error)"))
        }
        guard let workDirectory else {
            return .failure(CorrectiveRejection(correctiveMessage: bareRepositoryCorrection))
        }
        guard let location = GitRepositoryLocation(workDirectory: workDirectory, root: root) else {
            return .failure(CorrectiveRejection(correctiveMessage: notInRepositoryCorrection))
        }
        return .success(location)
    }
}
