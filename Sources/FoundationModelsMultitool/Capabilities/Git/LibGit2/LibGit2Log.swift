// `LibGit2Log` — the log calls of the `LibGit2` layer: the commits that a ref
// reaches, newest first, with a limit and an optional path filter.
//
// git.md § "Verbs": `log` of the group `git` is a new verb (a revwalk); the source MCP
// tool has no log. The steps are the ones that the spike proved (git.md §
// "Spike result"):
//
// 1. `git_revwalk_new`, sorted topological and by time, pushed at the commit
//    that the ref names (`LibGit2Commit.swift`). Thus a commit comes before
//    each of its parents, and the newest commit comes first.
// 2. For a path filter, a tree diff from the first parent to the commit with
//    `git_diff_options.pathspec` (`firstParentDiff(of:limitedTo:)` in
//    `LibGit2Commit.swift`). A commit with no delta does not change the
//    path, and the walk goes on past it. A root commit diffs from no tree. A
//    merge commit diffs from its first parent only. Thus a merge that brings
//    in a change of the path from its second parent is in the log too. The
//    `git` command does not show that merge by default (history
//    simplification), but the commit that made the change is in both logs.
//
// The pathspec has `GIT_DIFF_DISABLE_PATHSPEC_MATCH`: the path is a literal
// path, not a glob, thus a `*` in a file name matches only that name. A folder
// path still matches each file below the folder.
//
// The walk leaves out the first `skip` commits that pass the path filter, in
// the order of the walk, and then reads at most `limit` commits. That is not
// always `git log --skip`: the order of a merge history can differ, and the
// path filter reads the first parent of a merge, where `git log` simplifies
// the history. It then
// looks for one more commit that passes the filter. That commit tells whether
// more commits stand behind the limit, and the layer does not give it. The
// walk never adds 1 to the limit, thus the largest integer is a limit too.
//
// With no path filter, the walk then counts the rest of the commits, thus the
// log has its total. The sort already read each commit before the first one
// came, thus the count adds no read of a commit. With a path filter, the log
// has no total: the count would read the tree diff of each commit of the
// history.
//
// The cancel: the sort of the walk reads the whole history before the first
// commit comes (`limit_list` and `sort_in_topological_order` in `revwalk.c`).
// A hide callback (`git_revwalk_add_hide_cb`) hides each commit after a
// cancel, thus that first read ends early. The loop over the commits reads
// the cancel at each step, and the tree diff of the path filter has its own
// callback (`firstParentDiff(of:limitedTo:)`).

import Foundation
import libgit2

/// The commits of one log, newest first.
struct LibGit2Log: Equatable, Sendable {

    /// The 40-hex sha of the commit that the ref named: the start of the
    /// walk.
    let startSha: String

    /// The commits, newest first, at most the limit.
    let commits: [LibGit2Commit]

    /// Whether more commits that match stand behind the last one, thus the
    /// limit cut the log.
    let hasMore: Bool

    /// The number of commits of the whole log, also the skipped commits, or
    /// `nil` for a log with a path filter.
    let total: Int?
}

extension LibGit2Repository {

    /// The sort of the walk: each commit before its parents, and the newest
    /// first.
    private static let newestFirstSorting = GIT_SORT_TOPOLOGICAL.rawValue | GIT_SORT_TIME.rawValue

    /// The value of the hide callback that hides a commit.
    private static let hideCommit: Int32 = 1

    /// The value of the hide callback that keeps a commit.
    private static let keepCommit: Int32 = 0

    /// The hide callback of each walk: it hides each commit after a cancel of
    /// the task of the call, thus the first read of the walk ends early.
    static let hidingAfterCancel: git_revwalk_hide_cb = { _, _ in
        Task.isCancelled ? hideCommit : keepCommit
    }

    /// The commits that `revision` reaches, newest first.
    ///
    /// - Parameters:
    ///   - revision: A ref, as `git_revparse_single` reads it.
    ///   - path: A path relative to the work folder, as libgit2 reads it. Only
    ///     the commits that change the file at the path, or a file below the
    ///     folder at the path, go into the log. `nil` keeps each commit.
    ///   - message: A text that the message of each commit of the log has,
    ///     with no case, as `git log -i --grep` with a fixed string reads it;
    ///     `nil` keeps each commit.
    ///   - skip: The number of commits that pass the filters to leave out
    ///     before the first commit of the log.
    ///   - limit: The largest number of commits in the log.
    /// - Returns: The log, with its total when `path` and `message` are `nil`,
    ///   or `nil` when the ref names no object.
    /// - Throws: ``LibGit2Error`` when the ref is not valid, when the object
    ///   that it names does not peel to a commit, or when the walk fails;
    ///   ``LibGit2/cancelled`` when the task of the call is cancelled.
    func log(
        fromRevision revision: String, touching path: String?, matching message: String? = nil, skip: Int,
        limit: Int
    ) throws(LibGit2Error) -> LibGit2Log? {
        guard var startID = try commitID(forRevision: revision) else { return nil }
        let walk = try LibGit2.makeHandle { walk in git_revwalk_new(&walk, handle) }
        defer { git_revwalk_free(walk) }
        try LibGit2.check(git_revwalk_sorting(walk, Self.newestFirstSorting))
        try LibGit2.check(git_revwalk_add_hide_cb(walk, Self.hidingAfterCancel, nil))
        try LibGit2.check(git_revwalk_push(walk, &startID))
        var skipped = 0
        let filter = Filter(path: path, message: message)
        while skipped < skip, try nextID(of: walk, passing: filter) != nil {
            skipped += 1
        }
        var commits: [LibGit2Commit] = []
        while commits.count < limit, let id = try nextID(of: walk, passing: filter) {
            commits.append(try commitFacts(withID: id))
        }
        let hasMore = commits.count == limit ? try nextID(of: walk, passing: filter) != nil : false
        let total =
            try filter.isEmpty ? skipped + commits.count + (hasMore ? 1 + restCount(of: walk) : 0) : nil
        return LibGit2Log(
            startSha: String(cString: git_oid_tostr_s(&startID)), commits: commits, hasMore: hasMore, total: total)
    }

    /// Counts the commits that a walk with no path filter has not given yet.
    ///
    /// - Parameter walk: The walk, sorted and pushed.
    /// - Returns: The number of the commits.
    /// - Throws: ``LibGit2Error`` when the walk fails; ``LibGit2/cancelled``
    ///   when the task of the call is cancelled.
    private func restCount(of walk: OpaquePointer) throws(LibGit2Error) -> Int {
        var count = 0
        while try nextID(of: walk, passing: Filter(path: nil, message: nil)) != nil {
            count += 1
        }
        return count
    }

    // MARK: - The walk

    /// The filters of a log: the path that each commit changes and the text
    /// that its message has.
    private struct Filter {
        /// The path that the commit must change, or `nil`.
        let path: String?

        /// The text that the message of the commit must have, with no case,
        /// or `nil`.
        let message: String?

        /// Tells if the filter keeps each commit.
        var isEmpty: Bool { path == nil && message == nil }
    }

    /// The id of the next commit of a walk that passes the filters.
    ///
    /// - Parameters:
    ///   - walk: The walk, sorted and pushed.
    ///   - filter: The filters.
    /// - Returns: The id, or `nil` at the end of the walk.
    /// - Throws: ``LibGit2Error`` when the walk or a commit read fails;
    ///   ``LibGit2/cancelled`` when the task of the call is cancelled, also
    ///   when the hide callback ended the walk.
    private func nextID(of walk: OpaquePointer, passing filter: Filter) throws(LibGit2Error) -> git_oid? {
        var id = git_oid()
        while true {
            try LibGit2.checkCancellation()
            let status = git_revwalk_next(&id, walk)
            guard status != GIT_ITEROVER.rawValue else {
                try LibGit2.checkCancellation()
                return nil
            }
            try LibGit2.check(status)
            if try passes(id, filter: filter) { return id }
        }
    }

    /// Whether one commit of the walk passes the filters.
    ///
    /// - Parameters:
    ///   - id: The id of the commit.
    ///   - filter: The filters.
    /// - Returns: `true` when the message of the commit has the text of the
    ///   filter, with no case, and the commit changes its path.
    /// - Throws: ``LibGit2Error`` when the commit or its trees cannot be read.
    private func passes(_ id: git_oid, filter: Filter) throws(LibGit2Error) -> Bool {
        guard !filter.isEmpty else { return true }
        return try withCommit(id: id) { commit throws(LibGit2Error) in
            if let message = filter.message {
                let text = git_commit_message(commit).map { String(cString: $0) } ?? ""
                guard text.range(of: message, options: .caseInsensitive) != nil else { return false }
            }
            guard let path = filter.path else { return true }
            return try changes(commit, path: path)
        }
    }

    // MARK: - The path filter

    /// Whether `commit` changes the file at `path`, or a file below the folder
    /// at `path`, against its first parent.
    ///
    /// - Parameters:
    ///   - commit: The open commit.
    ///   - path: The path relative to the work folder.
    /// - Returns: `true` when the tree diff has a delta.
    /// - Throws: ``LibGit2Error`` when a tree or the diff cannot be read.
    private func changes(_ commit: OpaquePointer, path: String) throws(LibGit2Error) -> Bool {
        let diff = try firstParentDiff(of: commit, limitedTo: path)
        defer { git_diff_free(diff) }
        return git_diff_num_deltas(diff) > 0
    }
}
