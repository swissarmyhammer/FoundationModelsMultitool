// `LibGit2MergeTarget` — the merge-target call of the `LibGit2` layer: the
// local branch that a branch merges back to (its parent branch).
//
// A port of `find_merge_target_for_issue` in
// `../swissarmyhammer/crates/swissarmyhammer-git/src/operations.rs`, with its
// steps `collect_candidate_branches`, `find_best_scoring_branch`,
// `score_candidate`, `find_merge_base_with_time`, `compute_merge_score`, and
// `count_commits_between`. The rules are the ones of the source, in this
// order:
//
// 1. The candidates are the local branches, in the order of libgit2, except
//    the branch itself. When the branch name holds a `/`, a branch with the
//    same first name part (for example `issue/` for `issue/42`) is a sibling,
//    not a candidate.
// 2. A candidate gets no rank when its commit or the merge-base commit cannot
//    be read, or when it has no merge-base with the branch (no history in
//    common).
// 3. The rank of a candidate compares three facts, in this order:
//    - distance: the number of commits from the merge-base to the tip of the
//      branch. A smaller distance ranks higher;
//    - perfect match: a merge-base that is the tip of the candidate ranks
//      higher;
//    - recency: a newer committer time of the merge-base ranks higher.
// 4. The first candidate with the highest rank wins.
// 5. No candidate with a rank while there are candidates: no target (an
//    orphan branch).
// 6. No candidate at all: the main branch (`main`, else `master`). When there
//    is no main branch, or the main branch is the branch itself: no target.
//
// The source gives an error where this layer gives `nil` (rules 5 and 6, and
// a branch that is not a local branch), and its caller reads each error as
// "no parent". The caller of this layer reads `nil` the same way.
//
// Two steps differ from the source on purpose.
//
// - The source adds the three facts of rule 3 into one score with weights
//   that have no source: max(1000 − d, 0) × 1000 for the distance, 100 for a
//   perfect match, and the committer time ÷ 1000 for the recency. The intent
//   of the weights is that the distance outweighs the other parts, and the
//   recency is a small part. The weights do not do that: a merge-base more
//   than 1 000 000 seconds newer outweighed one commit of distance, more than
//   100 000 seconds newer outweighed a perfect match, and each distance of
//   1000 commits or more tied. This layer compares the facts in order (an
//   order of rank, with no weight), which is what that intent says.
// - When the source cannot count the commits of rule 3, it takes the largest
//   count as the distance, and a type conversion makes that count −1, which
//   then gets the best distance score. The comment of the source says that
//   such a candidate counts as unrelated, thus this layer ranks it below each
//   counted distance.
//
// A real behavior of the source that the port keeps: on `main`, a branch whose
// tip is in the history of `main` is a candidate with a perfect match, thus it
// is the target of `main`.

import Foundation
import libgit2

extension LibGit2Repository {

    /// The separator between the parts of a branch name.
    private static let branchNameSeparator: Character = "/"

    /// The local branch that `branch` merges back to.
    ///
    /// The rules are in the header of this file.
    ///
    /// - Parameter branch: The name of the local branch.
    /// - Returns: The name of the target branch, or `nil` when the branch has
    ///   no target: it is not a local branch, it is an orphan, or it is the
    ///   main branch with no other branch.
    /// - Throws: ``LibGit2Error`` when the branch or the list of branches
    ///   cannot be read; ``LibGit2/cancelled`` when the task of the call is
    ///   cancelled.
    func mergeTarget(forBranch branch: String) throws(LibGit2Error) -> String? {
        guard let branchID = try branchCommitID(named: branch) else { return nil }
        let names = try localBranchNames()
        let candidates = Self.candidates(among: names, forBranch: branch)
        if let best = try bestCandidate(among: candidates, forCommit: branchID) { return best }
        guard candidates.isEmpty, let main = Self.mainBranchName(among: names), !main.hasSameBytes(as: branch) else {
            return nil
        }
        return main
    }

    /// The rank of a candidate (rule 3): a greater rank is a better target.
    ///
    /// The facts compare in order: the distance, then the perfect match, then
    /// the recency. A later fact decides only when each earlier fact is the
    /// same. No weight adds them, thus no fact can outweigh an earlier one.
    struct MergeRank: Comparable {
        /// The number of commits from the merge-base to the tip of the
        /// branch, or `nil` when it cannot be counted. A smaller count ranks
        /// higher, and `nil` ranks below each count.
        let distance: Int?

        /// Whether the merge-base is the tip of the candidate.
        let isPerfectMatch: Bool

        /// The committer time of the merge-base, in seconds. A newer time
        /// ranks higher.
        let mergeBaseTime: Int64

        /// Whether `lhs` is a worse target than `rhs`.
        ///
        /// - Parameters:
        ///   - lhs: A rank.
        ///   - rhs: The other rank.
        /// - Returns: `true` when the first fact that differs ranks `lhs`
        ///   lower.
        static func < (lhs: MergeRank, rhs: MergeRank) -> Bool {
            if lhs.distance != rhs.distance {
                return isFarther(lhs.distance, than: rhs.distance)
            }
            if lhs.isPerfectMatch != rhs.isPerfectMatch {
                return rhs.isPerfectMatch
            }
            return lhs.mergeBaseTime < rhs.mergeBaseTime
        }

        /// Whether `distance` is farther than `other`. A distance that cannot
        /// be counted is the farthest.
        ///
        /// - Parameters:
        ///   - distance: A distance, or `nil`.
        ///   - other: The other distance, or `nil`.
        /// - Returns: `true` when `distance` ranks lower.
        private static func isFarther(_ distance: Int?, than other: Int?) -> Bool {
            switch (distance, other) {
            case (nil, .some):
                return true
            case (.some(let count), .some(let otherCount)):
                return count > otherCount
            case (_, nil):
                return false
            }
        }
    }

    // MARK: - Steps

    /// The candidates of rule 1: each name except the branch and its
    /// siblings.
    ///
    /// - Parameters:
    ///   - names: The names of the local branches, in the order of libgit2.
    ///   - branch: The name of the branch.
    /// - Returns: The candidates, in the order of `names`.
    static func candidates(among names: [String], forBranch branch: String) -> [String] {
        let siblingPrefix = branch.firstIndex(of: branchNameSeparator).map { separator in
            String(branch[...separator])
        }
        // By the bytes: git keeps two names that Swift calls equal as two branches.
        return names.filter { name in
            !name.hasSameBytes(as: branch)
                && !(siblingPrefix.map { prefix in name.utf8.starts(with: prefix.utf8) } ?? false)
        }
    }

    /// The candidate with the highest rank (rules 2 to 4).
    ///
    /// The loop reads the cancel at each candidate, and a cancel during a
    /// rank ends the choice with the cancel too
    /// (``rank(ofCandidate:forCommit:)``). Thus a cancel gives no choice.
    ///
    /// Internal, not private, thus a gate test calls it in a cancelled task.
    ///
    /// - Parameters:
    ///   - candidates: The candidates, in the order of libgit2.
    ///   - branchID: The id of the commit at the tip of the branch.
    /// - Returns: The first candidate with the highest rank, or `nil` when
    ///   no candidate has a rank.
    /// - Throws: ``LibGit2/cancelled`` when the task of the call is
    ///   cancelled.
    func bestCandidate(
        among candidates: [String], forCommit branchID: git_oid
    ) throws(LibGit2Error) -> String? {
        var best: (name: String, rank: MergeRank)?
        for name in candidates {
            try LibGit2.checkCancellation()
            guard let rank = try rank(ofCandidate: name, forCommit: branchID), best.map({ rank > $0.rank }) ?? true
            else {
                continue
            }
            best = (name, rank)
        }
        return best?.name
    }

    /// The rank of one candidate (rules 2 and 3).
    ///
    /// The source reads the commit of the candidate and the merge-base
    /// leniently: a candidate that it cannot read gets no rank. This step
    /// does the same, thus a failed read of the candidate gives `nil`. A
    /// cancel is not a failed read: it ends the rank with the cancel. Else
    /// the count of rule 3 would be unknown, and a cancel would still give
    /// the candidate a rank.
    ///
    /// - Parameters:
    ///   - candidate: The name of the candidate branch.
    ///   - branchID: The id of the commit at the tip of the branch.
    /// - Returns: The rank, or `nil` when the candidate or the merge-base
    ///   cannot be read, or when the candidate has no merge-base with the
    ///   branch.
    /// - Throws: ``LibGit2/cancelled`` when the task of the call is
    ///   cancelled.
    private func rank(ofCandidate candidate: String, forCommit branchID: git_oid) throws(LibGit2Error) -> MergeRank? {
        guard var targetID = try? branchCommitID(named: candidate) else { return nil }
        var branchID = branchID
        var mergeBase = git_oid()
        guard git_merge_base(&mergeBase, handle, &branchID, &targetID) == GIT_OK.rawValue,
            let mergeBaseTime = try? withCommit(id: mergeBase, { commit in Int64(git_commit_time(commit)) })
        else {
            return nil
        }
        let distance: Int?
        do {
            distance = try commitCount(from: mergeBase, to: branchID)
        } catch where error.isCancelled {
            throw error
        } catch {
            distance = nil
        }
        return MergeRank(
            distance: distance,
            isPerfectMatch: git_oid_equal(&mergeBase, &targetID) == LibGit2.trueValue,
            mergeBaseTime: mergeBaseTime)
    }

    /// The number of commits that `tip` reaches and `base` does not.
    ///
    /// After the walk, the function reads the cancel, thus an empty walk of a
    /// cancel is not a count of 0 (``withCountingWalk(from:to:_:)`` tells why
    /// the walk is then empty).
    ///
    /// Internal, not private, thus a gate test calls it in a cancelled task.
    ///
    /// - Parameters:
    ///   - base: The id of the older commit, which the walk hides.
    ///   - tip: The id of the newer commit, which the walk starts at.
    /// - Returns: The number of commits.
    /// - Throws: ``LibGit2Error`` when the walk fails;
    ///   ``LibGit2/cancelled`` when the task of the call is cancelled.
    func commitCount(from base: git_oid, to tip: git_oid) throws(LibGit2Error) -> Int {
        let count = try withCountingWalk(from: base, to: tip) { walk throws(LibGit2Error) in try Self.count(of: walk) }
        try LibGit2.checkCancellation()
        return count
    }

    /// Makes the walk from `tip` that hides `base`, runs `body` with it, and
    /// frees it.
    ///
    /// `git_revwalk_hide` makes the first step of the walk read each commit
    /// from the tip to the base (`limit_list` in `revwalk.c`). The hide
    /// callback of the layer hides each commit after a cancel, thus that read
    /// ends early, and the walk then has no commit.
    ///
    /// Internal, not private, thus a gate test counts a walk that it makes in
    /// a cancelled task.
    ///
    /// - Parameters:
    ///   - base: The id of the older commit, which the walk hides.
    ///   - tip: The id of the newer commit, which the walk starts at.
    ///   - body: The work to do with the walk. The walk is valid only while
    ///     `body` runs.
    /// - Returns: The value of `body`.
    /// - Throws: ``LibGit2Error`` when the walk cannot be made, or the error
    ///   of `body`.
    func withCountingWalk<Value>(
        from base: git_oid, to tip: git_oid, _ body: (_ walk: OpaquePointer) throws(LibGit2Error) -> Value
    ) throws(LibGit2Error) -> Value {
        var base = base
        var tip = tip
        let walk = try LibGit2.makeHandle { walk in git_revwalk_new(&walk, handle) }
        defer { git_revwalk_free(walk) }
        try LibGit2.check(git_revwalk_add_hide_cb(walk, Self.hidingAfterCancel, nil))
        try LibGit2.check(git_revwalk_push(walk, &tip))
        try LibGit2.check(git_revwalk_hide(walk, &base))
        return try body(walk)
    }

    /// The number of the commits of a walk.
    ///
    /// The steps of the loop only take the next commit of the sorted list,
    /// thus the loop itself reads no cancel: the hide callback of the walk
    /// ends its first step.
    ///
    /// - Parameter walk: The walk, pushed and hidden.
    /// - Returns: The number of commits.
    /// - Throws: ``LibGit2Error`` when a step of the walk fails.
    static func count(of walk: OpaquePointer) throws(LibGit2Error) -> Int {
        var count = 0
        var id = git_oid()
        var status = git_revwalk_next(&id, walk)
        while status != GIT_ITEROVER.rawValue {
            try LibGit2.check(status)
            count += 1
            status = git_revwalk_next(&id, walk)
        }
        return count
    }
}
