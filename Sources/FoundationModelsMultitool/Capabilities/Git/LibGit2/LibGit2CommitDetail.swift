// `LibGit2CommitDetail` — the commit detail call of the `LibGit2` layer: the
// full message, the parents, and the line counts of each file that one commit
// changes.
//
// `tools.git.commit` shows the facts of one commit, the same as the `git_show`
// tool of docker-agent. The steps are:
//
// 1. Find the commit that the ref names (`commit(forRevision:)` in
//    `LibGit2Commit.swift`). A ref that names no object gives no detail.
// 2. Diff the tree of the first parent to the tree of the commit
//    (`firstParentDiff(of:limitedTo:)`). A root commit diffs from no tree,
//    thus each of its files is added. A merge commit diffs from its first
//    parent only, the same as `git show --first-parent`.
// 3. Find the renames with `git_diff_find_similar` and
//    `GIT_DIFF_FIND_RENAMES`. The flag is explicit, thus the `diff.renames`
//    setting of the host does not change the result.
// 4. Make one patch for each delta (`git_patch_from_diff`) and count its lines
//    (`git_patch_line_stats`). A binary file has no lines, thus it gives no
//    counts.
//
// The files stay in the order that the diff gives them. Each path is copied
// before the patch and the diff are freed.
//
// The cancel: the tree diff has a progress callback that stops it
// (`treeDiff(from:to:limitedTo:)` in `LibGit2Commit.swift`). The loop over the
// files reads the cancel at each file, and the print of the patch has a line
// callback that stops it. `git_diff_find_similar` has no callback, thus the
// search of the renames runs to its end.

import Foundation
import libgit2

/// The detail of one commit: its facts, its full message, its parents, and the
/// files that it changes against its first parent.
struct LibGit2CommitDetail: Equatable, Sendable {

    /// The sha, the author, the date, and the subject of the commit.
    let facts: LibGit2Commit

    /// The full message of the commit (`git_commit_message`): the subject, and
    /// the body after it.
    let message: String

    /// The 40-hex sha of each parent, the first parent first. Empty for a root
    /// commit.
    let parentShas: [String]

    /// The files that the commit changes against its first parent, in the
    /// order of the diff.
    let files: [LibGit2FileStat]
}

/// One file that a commit changes, with its line counts.
struct LibGit2FileStat: Equatable, Sendable {

    /// The path of the file after the commit, relative to the work folder. For
    /// a deleted file, the path before the commit.
    let path: String

    /// The path of the file before the commit, only for a renamed file.
    let oldPath: String?

    /// The change: ``addedStatus``, ``modifiedStatus``, ``deletedStatus``, or
    /// ``renamedStatus``.
    let status: String

    /// The number of lines that the commit adds to the file, or `nil` for a
    /// binary file.
    let additions: Int?

    /// The number of lines that the commit removes from the file, or `nil` for
    /// a binary file.
    let deletions: Int?
}

extension LibGit2FileStat {

    /// The status of a file that the commit adds.
    static let addedStatus = "added"

    /// The status of a file that the commit changes, and of a delta that has
    /// no name of its own, for example a change of the file type.
    static let modifiedStatus = "modified"

    /// The status of a file that the commit removes.
    static let deletedStatus = "deleted"

    /// The status of a file that the commit moves to a new path.
    static let renamedStatus = "renamed"
}

extension LibGit2Repository {

    /// The status text of each delta kind that has a name of its own.
    private static let statusNames: [git_delta_t.RawValue: String] = [
        GIT_DELTA_ADDED.rawValue: LibGit2FileStat.addedStatus,
        GIT_DELTA_MODIFIED.rawValue: LibGit2FileStat.modifiedStatus,
        GIT_DELTA_DELETED.rawValue: LibGit2FileStat.deletedStatus,
        GIT_DELTA_RENAMED.rawValue: LibGit2FileStat.renamedStatus,
    ]

    /// The version of `git_diff_find_options` that this layer fills.
    private static let findOptionsVersion = UInt32(GIT_DIFF_FIND_OPTIONS_VERSION)

    /// The kinds of line of a patch that get their mark before their text: a
    /// line that the commit adds, removes, or keeps. The same rule as
    /// `git_diff_to_buf`.
    private static let markedLineKinds: Set<UInt32> = [
        GIT_DIFF_LINE_ADDITION.rawValue, GIT_DIFF_LINE_DELETION.rawValue, GIT_DIFF_LINE_CONTEXT.rawValue,
    ]

    /// The bytes of a patch that the print of a diff writes.
    ///
    /// A class, because libgit2 gives the callback of the print a pointer,
    /// and the callback adds to the bytes behind that pointer.
    private final class PatchBytes {
        /// The bytes so far.
        var bytes: [UInt8] = []
    }

    /// The line callback of the print of a patch: it adds each line to the
    /// ``PatchBytes`` of the payload, the same as `git_diff_to_buf`, and stops
    /// the print after a cancel of the task of the call.
    private static let appendingLine: git_diff_line_cb = { _, _, line, payload in
        guard LibGit2.callbackStatus == LibGit2.continueStatus else { return LibGit2.cancelStatus }
        guard let line = line?.pointee, let payload else { return LibGit2.continueStatus }
        let patch = Unmanaged<PatchBytes>.fromOpaque(payload).takeUnretainedValue()
        let mark = UInt8(bitPattern: line.origin)
        if markedLineKinds.contains(UInt32(mark)) { patch.bytes.append(mark) }
        patch.bytes.append(contentsOf: UnsafeRawBufferPointer(start: line.content, count: line.content_len))
        return LibGit2.continueStatus
    }

    /// Reads the detail of the commit that `revision` names.
    ///
    /// - Parameter revision: A ref, as `git_revparse_single` reads it.
    /// - Returns: The detail, or `nil` when no object has that name.
    /// - Throws: ``LibGit2Error`` when the ref is not valid, when the object
    ///   that it names does not peel to a commit, or when a tree, the diff, or
    ///   a patch cannot be read.
    func commitDetail(forRevision revision: String) throws(LibGit2Error) -> LibGit2CommitDetail? {
        guard let commit = try commit(forRevision: revision) else { return nil }
        defer { git_commit_free(commit) }
        return LibGit2CommitDetail(
            facts: try Self.facts(of: commit),
            message: git_commit_message(commit).map { String(cString: $0) } ?? "",
            parentShas: Self.parentShas(of: commit),
            files: try fileStats(of: commit))
    }

    /// Reads the patch of the commit that `revision` names against its first
    /// parent, as `git show` prints it: one `diff --git` section per file.
    ///
    /// `tools.git.show` with no path gives this patch after the message of
    /// the commit (SWE-bench run bench24-1023b, django__django-14999).
    ///
    /// - Parameters:
    ///   - revision: A ref, as `git_revparse_single` reads it.
    ///   - path: A path relative to the work folder that limits the patch to
    ///     the files below it, or `nil` for each file.
    ///   - isOmitted: Tells if a path relative to the work folder is left out
    ///     of the patch, or `nil` to keep each file: a file whose path, or
    ///     whose path before a rename, it names has no section. The verbs
    ///     give the denied paths of the host here. With a `path`, the renames come from the diff of the whole
    ///     commit, because the limit to `path` hides a rename from a path
    ///     outside it: such a file is new for the limited diff, and it holds
    ///     the content of the omitted path.
    /// - Returns: The patch text, or `nil` when no object has that name.
    /// - Throws: ``LibGit2Error`` when the ref is not valid, when the object
    ///   that it names does not peel to a commit, or when a tree, the diff, or
    ///   the patch cannot be read; ``LibGit2/cancelled`` when the task of the
    ///   call is cancelled.
    func commitPatch(
        forRevision revision: String,
        limitedTo path: String?,
        omitting isOmitted: ((_ repositoryPath: String) -> Bool)?
    ) throws(LibGit2Error) -> String? {
        guard let commit = try commit(forRevision: revision) else { return nil }
        defer { git_commit_free(commit) }
        let diff = try firstParentDiff(of: commit, limitedTo: path)
        defer { git_diff_free(diff) }
        try Self.findRenames(in: diff)
        guard let isOmitted, path != nil else {
            noteReads(of: Self.keptPaths(of: diff, omitting: isOmitted))
            return try Self.patchText(of: diff, omitting: isOmitted)
        }
        let renamedFromOmitted = try newPathsOfRenames(of: commit, omitting: isOmitted)
        let isLeftOut = { path in isOmitted(path) || renamedFromOmitted.contains(path) }
        noteReads(of: Self.keptPaths(of: diff, omitting: isLeftOut))
        return try Self.patchText(of: diff, omitting: isLeftOut)
    }

    /// The paths of each delta of a diff that no omitted path names.
    ///
    /// - Parameters:
    ///   - diff: The diff.
    ///   - isOmitted: Tells if a path relative to the work folder is left out,
    ///     or `nil` to keep each delta.
    /// - Returns: The old and the new path of each kept delta.
    private static func keptPaths(
        of diff: OpaquePointer, omitting isOmitted: ((_ repositoryPath: String) -> Bool)?
    ) -> [String] {
        (0..<git_diff_num_deltas(diff)).flatMap { index in
            let paths = paths(ofDeltaAt: index, in: diff)
            return paths.contains { path in isOmitted?(path) ?? false } ? [] : paths
        }
    }

    /// The new path of each rename of a commit, against its first parent,
    /// whose old path or new path is omitted.
    ///
    /// - Parameters:
    ///   - commit: The open commit.
    ///   - isOmitted: Tells if a path relative to the work folder is omitted.
    /// - Returns: The new paths, relative to the work folder.
    /// - Throws: ``LibGit2Error`` when a tree or the diff cannot be read;
    ///   ``LibGit2/cancelled`` when the task of the call is cancelled.
    private func newPathsOfRenames(
        of commit: OpaquePointer,
        omitting isOmitted: (_ repositoryPath: String) -> Bool
    ) throws(LibGit2Error) -> Set<String> {
        let diff = try firstParentDiff(of: commit, limitedTo: nil)
        defer { git_diff_free(diff) }
        try Self.findRenames(in: diff)
        return Set(
            (0..<git_diff_num_deltas(diff)).compactMap { index in
                let paths = Self.paths(ofDeltaAt: index, in: diff)
                return paths.contains(where: isOmitted) ? paths.last : nil
            })
    }

    /// The patch of a diff, as `git show` prints it, with no section of an
    /// omitted file.
    ///
    /// The print makes one patch for each delta that it keeps
    /// (`git_patch_from_diff`) and prints it with `git_patch_print`, which
    /// writes the same lines as `git_diff_print` writes for that delta. A
    /// delta that libgit2 gives no patch for is skipped, as `git_diff_print`
    /// skips it. The line callback of the print reads the cancel at each
    /// line. Internal, not private, thus a gate test calls it in a cancelled
    /// task with a diff that it made before the cancel.
    ///
    /// - Parameters:
    ///   - diff: The diff. The caller keeps it and frees it.
    ///   - isOmitted: Tells if a path relative to the work folder is left out,
    ///     or `nil` to keep each delta: a delta whose old or new path it
    ///     names has no section.
    /// - Returns: The text of the patch.
    /// - Throws: ``LibGit2Error`` when a patch cannot be made or printed;
    ///   ``LibGit2/cancelled`` when the task of the call is cancelled.
    static func patchText(
        of diff: OpaquePointer,
        omitting isOmitted: ((_ repositoryPath: String) -> Bool)?
    ) throws(LibGit2Error) -> String {
        let patch = PatchBytes()
        let payload = Unmanaged.passUnretained(patch).toOpaque()
        let isKept = { (index: Int) in
            guard let isOmitted else { return true }
            return !paths(ofDeltaAt: index, in: diff).contains(where: isOmitted)
        }
        try withExtendedLifetime(patch) { () throws(LibGit2Error) in
            for index in 0..<git_diff_num_deltas(diff) where isKept(index) {
                var filePatch: OpaquePointer?
                try LibGit2.check(git_patch_from_diff(&filePatch, diff, index))
                guard let filePatch else { continue }
                defer { git_patch_free(filePatch) }
                try LibGit2.check(git_patch_print(filePatch, appendingLine, payload))
            }
        }
        return String(decoding: patch.bytes, as: UTF8.self)
    }

    /// The old and the new path of one delta of a diff.
    ///
    /// - Parameters:
    ///   - index: The index of the delta in the diff.
    ///   - diff: The diff.
    /// - Returns: The paths, relative to the work folder.
    private static func paths(ofDeltaAt index: Int, in diff: OpaquePointer) -> [String] {
        guard let delta = git_diff_get_delta(diff, index)?.pointee else { return [] }
        return [delta.old_file.path, delta.new_file.path].compactMap { path in path.map { String(cString: $0) } }
    }

    // MARK: - Steps

    /// Finds the renames of a diff with `git_diff_find_similar` and
    /// `GIT_DIFF_FIND_RENAMES`, thus the `diff.renames` setting of the host
    /// does not change the result.
    ///
    /// - Parameter diff: The diff, which the call changes in place.
    /// - Throws: ``LibGit2Error`` when the renames cannot be found.
    private static func findRenames(in diff: OpaquePointer) throws(LibGit2Error) {
        var options = git_diff_find_options()
        try LibGit2.check(git_diff_find_options_init(&options, findOptionsVersion))
        options.flags = GIT_DIFF_FIND_RENAMES.rawValue
        try LibGit2.check(git_diff_find_similar(diff, &options))
    }

    /// The sha of each parent of an open commit, the first parent first.
    ///
    /// - Parameter commit: The open commit.
    /// - Returns: The 40-hex shas.
    private static func parentShas(of commit: OpaquePointer) -> [String] {
        (0..<git_commit_parentcount(commit))
            .compactMap { index in git_commit_parent_id(commit, index) }
            .map { id in String(cString: git_oid_tostr_s(id)) }
    }

    /// The files that an open commit changes against its first parent, with
    /// the renames found.
    ///
    /// - Parameter commit: The open commit.
    /// - Returns: The files, in the order of the diff.
    /// - Throws: ``LibGit2Error`` when a tree, the diff, or a patch cannot be
    ///   read; ``LibGit2/cancelled`` when the task of the call is cancelled.
    private func fileStats(of commit: OpaquePointer) throws(LibGit2Error) -> [LibGit2FileStat] {
        let diff = try firstParentDiff(of: commit, limitedTo: nil)
        defer { git_diff_free(diff) }
        try Self.findRenames(in: diff)
        return try Self.fileStats(in: diff)
    }

    /// The file and the line counts of each delta of a diff, in the order of
    /// the diff.
    ///
    /// The loop reads the cancel at each file. Internal, not private, thus a
    /// gate test calls it in a cancelled task with a diff that it made before
    /// the cancel.
    ///
    /// - Parameter diff: The diff. The caller keeps it and frees it.
    /// - Returns: The files and their line counts.
    /// - Throws: ``LibGit2Error`` when a patch cannot be read;
    ///   ``LibGit2/cancelled`` when the task of the call is cancelled.
    static func fileStats(in diff: OpaquePointer) throws(LibGit2Error) -> [LibGit2FileStat] {
        try (0..<git_diff_num_deltas(diff)).map { index throws(LibGit2Error) in
            try LibGit2.checkCancellation()
            return try fileStat(of: diff, at: index)
        }
    }

    /// The file and the line counts of one delta of a diff.
    ///
    /// - Parameters:
    ///   - diff: The diff.
    ///   - index: The index of the delta in the diff.
    /// - Returns: The file and its line counts.
    /// - Throws: ``LibGit2Error`` when the patch cannot be made, or when its
    ///   line counts cannot be read.
    private static func fileStat(of diff: OpaquePointer, at index: Int) throws(LibGit2Error) -> LibGit2FileStat {
        let patch = try LibGit2.makeHandle { patch in git_patch_from_diff(&patch, diff, index) }
        defer { git_patch_free(patch) }
        let delta = git_patch_get_delta(patch).pointee
        let counts = try lineCounts(of: patch, delta: delta)
        return LibGit2FileStat(
            path: String(cString: delta.new_file.path),
            oldPath: delta.status == GIT_DELTA_RENAMED ? String(cString: delta.old_file.path) : nil,
            status: statusNames[delta.status.rawValue] ?? LibGit2FileStat.modifiedStatus,
            additions: counts?.additions,
            deletions: counts?.deletions)
    }

    /// The number of lines that a patch adds and removes.
    ///
    /// - Parameters:
    ///   - patch: The patch.
    ///   - delta: The delta of the patch. Its binary flag is set when the
    ///     patch loads the content of the file.
    /// - Returns: The counts, or `nil` for a binary file.
    /// - Throws: ``LibGit2Error`` when the counts cannot be read.
    private static func lineCounts(
        of patch: OpaquePointer,
        delta: git_diff_delta
    ) throws(LibGit2Error) -> (additions: Int, deletions: Int)? {
        guard delta.flags & GIT_DIFF_FLAG_BINARY.rawValue == 0 else { return nil }
        var additions = 0
        var deletions = 0
        try LibGit2.check(git_patch_line_stats(nil, &additions, &deletions, patch))
        return (additions, deletions)
    }
}
