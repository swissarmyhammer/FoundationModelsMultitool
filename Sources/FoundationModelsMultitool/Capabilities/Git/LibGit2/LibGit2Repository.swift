// `LibGit2Repository` — one open libgit2 repository, and the owner of its
// `git_repository *`.
//
// git.md § "Decisions", item 10: the libgit2 objects are not `Sendable`. Each
// verb opens, uses, and frees them inside one call, and `GitContext` holds
// the path of the repository, not an open handle. Thus this type is a class
// with no `Sendable` conformance: its `deinit` frees the handle one time, when
// the last reference goes, and the compiler stops a handle that tries to
// cross a task boundary.

import Foundation
import libgit2

/// One open libgit2 repository.
///
/// The repository frees its `git_repository *` in `deinit`. Open it, use it,
/// and let it go inside one verb call.
final class LibGit2Repository {

    /// The `git_repository_open_flag_t` set of the search: no flag.
    ///
    /// With no flag, `git_repository_open_ext` searches each parent folder
    /// (no `GIT_REPOSITORY_OPEN_NO_SEARCH`), stops at a file system boundary
    /// (no `GIT_REPOSITORY_OPEN_CROSS_FS`), and does not read the `GIT_DIR`
    /// environment (no `GIT_REPOSITORY_OPEN_FROM_ENV`). Thus the root alone
    /// decides the repository, and not the environment of the host.
    private static let discoveryFlags: UInt32 = 0

    /// The open `git_repository *`. This instance owns it.
    ///
    /// Internal, not private, thus the functions of the `LibGit2` layer in
    /// other files (for example `LibGit2Blame.swift`) can call libgit2 with
    /// it. A verb never reads it: no verb calls the C API directly.
    let handle: OpaquePointer

    /// Opens the repository that contains `directory`.
    ///
    /// The search starts at `directory` and goes up through each parent
    /// folder, the same as the `git` command does (see ``discoveryFlags``).
    /// Thus a subfolder of a work folder opens the repository above it.
    ///
    /// - Parameter directory: The folder to start the search at.
    /// - Throws: ``LibGit2Error`` when libgit2 cannot start, or when no
    ///   repository contains `directory` (``LibGit2Error/isNotFound``), or
    ///   when the repository cannot be opened.
    init(discoveringFrom directory: URL) throws(LibGit2Error) {
        try LibGit2.start()
        handle = try LibGit2.makeHandle { handle in
            git_repository_open_ext(&handle, directory.path, Self.discoveryFlags, nil)
        }
    }

    deinit {
        git_repository_free(handle)
    }

    /// The work folder of the repository, or `nil` for a bare repository.
    ///
    /// libgit2 gives the real path of the folder (for example
    /// `/private/var/...` on macOS). Compare it with a path from `realpath`,
    /// not with a path from `URL.resolvingSymlinksInPath()`, which removes
    /// the `/private` prefix.
    var workDirectory: URL? {
        git_repository_workdir(handle).map { URL(fileURLWithPath: String(cString: $0), isDirectory: true) }
    }

    /// Records files whose content a read of the repository reaches
    /// (`ReadReach`). Each function of the `LibGit2` layer that gives the
    /// content of files, or the list of the changed files, records them here,
    /// thus each git read, diff and status asks the check of the host about
    /// them.
    ///
    /// - Parameter paths: The files, relative to the work folder. A
    ///   repository with no work folder cannot list their locations.
    func noteReads(of paths: [String]) {
        guard !paths.isEmpty else { return }
        guard let workDirectory else {
            ReadReach.noteUnlisted()
            return
        }
        ReadReach.note(paths.map { path in workDirectory.appendingPathComponent(path).path(percentEncoded: false) })
    }

    /// Records the files of the work folder, for a result that tells of each
    /// one whether it changed: the listed files, and the files that the
    /// status names (a removed file is in no listing).
    ///
    /// - Parameters:
    ///   - changed: The paths of the status, relative to the work folder.
    ///   - isOmitted: Tells if a path is left out of the result, or `nil`.
    /// - Throws: ``LibGit2Error`` when the files cannot be listed. The result
    ///   then does not leave the call.
    func noteReadsOfWorkTree(
        changed: [String], omitting isOmitted: ((_ repositoryPath: String) -> Bool)?
    ) throws(LibGit2Error) {
        guard ReadReach.isOpen else { return }
        noteReads(of: (try listedFiles() + changed).filter { path in !(isOmitted?(path) ?? false) })
    }

    /// Records the files of a commit and of its first parent, for a result
    /// that tells of each one whether the commit changed it.
    ///
    /// - Parameters:
    ///   - commit: The open commit.
    ///   - path: The path that limits the result, or `nil` for each file.
    ///   - isOmitted: Tells if a path is left out of the result, or `nil`.
    /// - Throws: ``LibGit2Error`` when a tree cannot be read.
    func noteReads(
        ofCommit commit: OpaquePointer, limitedTo path: String?,
        omitting isOmitted: ((_ repositoryPath: String) -> Bool)?
    ) throws(LibGit2Error) {
        guard ReadReach.isOpen else { return }
        let tree = try LibGit2.makeHandle { tree in git_commit_tree(&tree, commit) }
        defer { git_tree_free(tree) }
        let parentTree = try firstParentTree(of: commit)
        defer { if let parentTree { git_tree_free(parentTree) } }
        try noteReads(ofTrees: [parentTree, tree].compactMap(\.self), limitedTo: path, omitting: isOmitted)
    }

    /// Records each file of some trees.
    ///
    /// - Parameters:
    ///   - trees: The open trees. The caller keeps them.
    ///   - path: The path that limits the files, or `nil` for each file.
    ///   - isOmitted: Tells if a path is left out of the result, or `nil`.
    /// - Throws: ``LibGit2Error`` when a tree cannot be read.
    func noteReads(
        ofTrees trees: [OpaquePointer], limitedTo path: String?,
        omitting isOmitted: ((_ repositoryPath: String) -> Bool)?
    ) throws(LibGit2Error) {
        guard ReadReach.isOpen else { return }
        for tree in trees {
            // A diff from no tree names each file of the tree.
            let files = try treeDiff(from: nil, to: tree, limitedTo: path)
            defer { git_diff_free(files) }
            noteReads(of: try Self.newPaths(of: files).filter { file in !(isOmitted?(file) ?? false) })
        }
    }

    /// Opens the index of the repository, runs `body` with it, and frees it.
    ///
    /// Each function of the `LibGit2` layer that reads the index opens it
    /// here, thus the open step and the free step are written one time.
    ///
    /// - Parameter body: The work to do with the index. The index is valid
    ///   only while `body` runs.
    /// - Returns: The value of `body`.
    /// - Throws: ``LibGit2Error`` when the index cannot be opened, or the
    ///   error of `body`.
    func withIndex<Value>(_ body: (_ index: OpaquePointer) throws(LibGit2Error) -> Value) throws(LibGit2Error) -> Value {
        let index = try LibGit2.makeHandle { index in git_repository_index(&index, handle) }
        defer { git_index_free(index) }
        return try body(index)
    }
}
