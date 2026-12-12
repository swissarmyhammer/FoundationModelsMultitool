// `GitRepositoryState` — what the change feed of the `git` endpoint compares.
//
// The feed reads no path of a batch of the folder watch. At each batch it reads
// this state again, and it compares it with the state that it read before. The
// difference is one change, and the ids of the change say WHAT changed. A
// client reads the object of each id again: `status`, `branches`, `commits`.
//
//   - `head`: HEAD names another branch, or another commit.
//   - `branch:<name>`: a local branch was added, its commit moved, or it was
//     removed.
//   - `status:<path>`: a file differs from HEAD that did not, differs in
//     another way or in another content, or it does not differ any more.
//     The path is relative to the work folder.
//
// An event that changes none of these, for example a write of an object file,
// a refresh of the index, or an edit of an ignored file, gives no change.

import Foundation
import FoundationModelsExtras

/// What one read of a repository gave: HEAD, the local branches, and the files
/// that differ from HEAD.
struct GitRepositoryState: Equatable, Sendable {

    /// The id of the change of HEAD.
    static let headID = "head"

    /// The start of the id of the change of a local branch.
    static let branchPrefix = "branch:"

    /// The start of the id of the change of a file that differs from HEAD.
    static let statusPrefix = "status:"

    /// Where HEAD points.
    struct Head: Equatable, Sendable {
        /// The name of the branch that HEAD names, or `nil` for a detached HEAD
        /// and for a repository with no commit.
        let branch: String?

        /// The commit that HEAD names, or `nil` for a repository with no commit.
        let commit: String?
    }

    /// One file that differs from HEAD, as the feed compares it: its status,
    /// and its size and its time of change, so that a second edit of a file
    /// that is not clean is a change.
    struct File: Equatable, Sendable {
        /// The libgit2 status flags of the file.
        let flags: UInt32

        /// The size of the file in bytes, or `nil` for a file that is not on
        /// the disk.
        let size: UInt64?

        /// The time of the last change of the file, or `nil` for a file that is
        /// not on the disk.
        let modified: Date?
    }

    /// The state of a repository with no commit, no branch and no changed file:
    /// the state that a change is recorded against when the first read failed.
    static let empty = GitRepositoryState(head: Head(branch: nil, commit: nil), branches: [:], files: [:])

    /// Where HEAD points.
    let head: Head

    /// The commit of each local branch, by the name of the branch.
    let branches: [String: String]

    /// The files that differ from HEAD, by their path relative to the work
    /// folder.
    let files: [String: File]

    /// Reads the state of the repository of a session folder.
    ///
    /// - Parameter location: The place of the session folder in its
    ///   repository. A file outside the session folder is in no state, as it is
    ///   in no result of the endpoint.
    /// - Returns: The state, with the path of each file relative to the session
    ///   folder.
    /// - Throws: ``LibGit2Error`` when libgit2 cannot read the repository. A
    ///   repository in the middle of a write of git can fail for a moment.
    static func read(location: GitRepositoryLocation) throws(LibGit2Error) -> GitRepositoryState {
        let repository = try LibGit2Repository(discoveringFrom: location.workDirectory)
        let head = Head(branch: try repository.currentBranchName(), commit: try repository.headCommitSha())
        let files = try repository.status().entries.compactMap { entry in
            location.rootRelativePath(fromRepositoryPath: entry.path).map { path in
                (path, file(of: entry, in: location.workDirectory))
            }
        }
        return GitRepositoryState(
            head: head, branches: try repository.branchTips(),
            files: Dictionary(files, uniquingKeysWith: { _, later in later }))
    }

    /// Reads the size and the time of change of one file that differs from
    /// HEAD.
    ///
    /// - Parameters:
    ///   - entry: The status entry of the file.
    ///   - workDirectory: The work folder.
    /// - Returns: The file. A file that is not on the disk (a removed file) has
    ///   no size and no time.
    private static func file(of entry: LibGit2StatusEntry, in workDirectory: URL) -> File {
        let attributes = try? FileManager.default.attributesOfItem(
            atPath: workDirectory.appendingPathComponent(entry.path).path)
        return File(
            flags: entry.flags, size: (attributes?[.size] as? NSNumber)?.uint64Value,
            modified: attributes?[.modificationDate] as? Date)
    }

    /// The change from an earlier state to this state.
    ///
    /// - Parameter old: The earlier state.
    /// - Returns: The ids that this state added, changed and removed, each list
    ///   in order. The lists are empty when the two states are the same.
    func change(since old: GitRepositoryState) -> ChangedIDs {
        let headChange = head == old.head ? [] : [Self.headID]
        let branchChange = Self.difference(from: old.branches, to: branches, idPrefix: Self.branchPrefix)
        let fileChange = Self.difference(from: old.files, to: files, idPrefix: Self.statusPrefix)
        return ChangedIDs(
            added: (branchChange.added + fileChange.added).sorted(),
            changed: (headChange + branchChange.changed + fileChange.changed).sorted(),
            removed: (branchChange.removed + fileChange.removed).sorted())
    }

    /// The difference between two reads of one kind of object.
    ///
    /// - Parameters:
    ///   - old: The objects of the earlier read, by name.
    ///   - new: The objects of the later read, by name.
    ///   - idPrefix: The start of the id of each object.
    /// - Returns: The ids of the objects that the later read added, changed and
    ///   removed.
    private static func difference<Value: Equatable>(
        from old: [String: Value], to new: [String: Value], idPrefix: String
    ) -> ChangedIDs {
        ChangedIDs(
            added: new.keys.filter { old[$0] == nil }.map { idPrefix + $0 },
            changed: new.filter { name, value in old[name].map { $0 != value } ?? false }.keys.map { idPrefix + $0 },
            removed: old.keys.filter { new[$0] == nil }.map { idPrefix + $0 })
    }
}
