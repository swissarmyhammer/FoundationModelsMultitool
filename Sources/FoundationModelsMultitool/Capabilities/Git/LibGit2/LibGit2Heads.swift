// `LibGit2Heads` — the calls of the `LibGit2` layer that the change feed of the
// `git` endpoint reads: the commit that HEAD names, the commit of each local
// branch, and the shared folder of the repository data.
//
// The feed compares what these calls give from one read to the next, thus a
// commit is a text of 40 hex digits, a value that is `Equatable` and `Sendable`.

import Foundation
import libgit2

extension LibGit2Repository {

    /// The folder that holds the data of the repository that all of its work
    /// trees share: the refs, the objects and the config. For a normal
    /// repository it is the `.git` folder. For a linked work tree it is the
    /// `.git` folder of the main work tree, and the HEAD and the index of the
    /// linked work tree are in a folder below it.
    ///
    /// libgit2 gives the real path of the folder.
    var commonDirectory: URL {
        URL(fileURLWithPath: String(cString: git_repository_commondir(handle)), isDirectory: true)
    }

    /// The 40-hex id of the commit that HEAD names.
    ///
    /// - Returns: The id, or `nil` for a HEAD that names a branch with no
    ///   commit (a new repository).
    /// - Throws: ``LibGit2Error`` when HEAD cannot be read.
    func headCommitSha() throws(LibGit2Error) -> String? {
        let head: OpaquePointer
        do {
            head = try LibGit2.makeHandle { head in git_repository_head(&head, handle) }
        } catch where error.code == GIT_EUNBORNBRANCH.rawValue || error.isNotFound {
            return nil
        }
        defer { git_reference_free(head) }
        return git_reference_target(head).map { id in Self.sha(of: id.pointee) }
    }

    /// The 40-hex id of the commit of each local branch.
    ///
    /// - Returns: The ids, by the name of the branch without `refs/heads/`.
    /// - Throws: ``LibGit2Error`` when the branches cannot be read;
    ///   ``LibGit2/cancelled`` when the task of the call is cancelled.
    func branchTips() throws(LibGit2Error) -> [String: String] {
        var tips: [String: String] = [:]
        for name in try localBranchNames() {
            if let id = try branchCommitID(named: name) {
                tips[name] = Self.sha(of: id)
            }
        }
        return tips
    }

    /// The text of the id of a commit.
    ///
    /// - Parameter id: The id.
    /// - Returns: The 40 hex digits.
    private static func sha(of id: git_oid) -> String {
        var id = id
        return String(cString: git_oid_tostr_s(&id))
    }
}
