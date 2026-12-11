// `LibGit2ListedFiles` — the file listing of the `LibGit2` layer: the files
// that the file listing of the git command line gives with `--cached --others
// --exclude-standard`, read in the process.
//
// The rule of the user: no git command line. In the App Sandbox the
// `/usr/bin/git` shim refuses to run, and a Mac with no developer tools has no
// git. Thus `FileWalker` reads the listing here, through libgit2, and starts
// no child process.
//
// The listing has two parts. Each entry of the index is in it (the `--cached`
// part), also an entry whose file the work folder no longer holds. Each file
// of the work folder that the index does not hold and that the ignore rules
// do not exclude is in it too (the `--others --exclude-standard` part). The
// status list gives that second part: the work folder side only, with each
// file of a new folder as its own entry. The status list and the index are
// read through the shared helpers of the layer (`statusEntries` and
// `withIndex`).
//
// The listing holds each index entry, also a gitlink (the entry of a
// submodule). `FileWalker` keeps only the paths that are regular files of the
// work folder, the same as its plain walk.
//
// The free rules are the same as in `LibGit2Status.swift`: each index entry
// and each status entry belong to their owner, thus the layer copies each
// path before it frees the owner.

import Foundation
import libgit2

extension LibGit2Repository {

    /// The `git_status_opt_t` flags of the listing: untracked files, and one
    /// entry for each file in a new folder. Ignored files are not in the
    /// list.
    private static let listingStatusFlags =
        GIT_STATUS_OPT_INCLUDE_UNTRACKED.rawValue | GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS.rawValue

    /// The folder of the repository data (the `.git` folder of a work
    /// folder).
    ///
    /// libgit2 gives the real path of the folder, the same as
    /// ``workDirectory``.
    var repositoryDirectory: URL {
        URL(fileURLWithPath: String(cString: git_repository_path(handle)), isDirectory: true)
    }

    /// The tracked files and the untracked files that the ignore rules do not
    /// exclude.
    ///
    /// The paths of the index come first, in the order of the index. The
    /// untracked paths come next, in the order of libgit2. Each path is in
    /// the list one time.
    ///
    /// - Returns: The paths relative to the work folder.
    /// - Throws: ``LibGit2Error`` when the index or the status cannot be
    ///   read.
    func listedFiles() throws(LibGit2Error) -> [String] {
        // By the bytes: git keeps two paths that Swift calls equal as two files, and the check of a read gets each.
        var seen = Set<[UInt8]>()
        return try (indexPaths() + untrackedPaths()).filter { path in seen.insert(Array(path.utf8)).inserted }
    }

    /// Tells if the ignore rules exclude a folder of the work folder, or a
    /// folder that holds it.
    ///
    /// The status list has no entry for a folder that holds no listed file,
    /// thus the walk of the folders asks for each folder here.
    ///
    /// - Parameter path: The path of the folder, relative to the work folder.
    /// - Returns: `true` when the rules exclude the folder.
    /// - Throws: ``LibGit2Error`` when the rules cannot be read.
    func ignores(folder path: String) throws(LibGit2Error) -> Bool {
        // The `/` at the end tells libgit2 that the path is a folder.
        try ignores(path: path + "/")
    }

    /// Tells if the ignore rules exclude a file of the work folder, or a
    /// folder that holds it: the rule of the status list for an untracked
    /// file.
    ///
    /// The file tree of the `files` endpoint reads one folder at a time
    /// (`FilesGraphLevels`), thus it asks here for each file of a folder that
    /// the index does not hold.
    ///
    /// - Parameter path: The path of the file, relative to the work folder.
    /// - Returns: `true` when the rules exclude the file.
    /// - Throws: ``LibGit2Error`` when the rules cannot be read.
    func ignores(file path: String) throws(LibGit2Error) -> Bool {
        try ignores(path: path)
    }

    /// Asks libgit2 if the ignore rules exclude a path.
    ///
    /// - Parameter path: The path, relative to the work folder, with a `/` at
    ///   its end for a folder.
    /// - Returns: `true` when the rules exclude the path.
    /// - Throws: ``LibGit2Error`` when the rules cannot be read.
    private func ignores(path: String) throws(LibGit2Error) -> Bool {
        var ignored: Int32 = 0
        try LibGit2.check(git_ignore_path_is_ignored(&ignored, handle, path))
        return ignored == LibGit2.trueValue
    }

    /// The path of each entry of the index.
    ///
    /// A file with a merge conflict has an entry for each stage, thus its
    /// path can be in this list more than one time.
    ///
    /// - Returns: The paths relative to the work folder, in the order of the
    ///   index.
    /// - Throws: ``LibGit2Error`` when the index cannot be read;
    ///   ``LibGit2/cancelled`` when the task of the call is cancelled.
    private func indexPaths() throws(LibGit2Error) -> [String] {
        try withIndex { index throws(LibGit2Error) in
            try (0..<git_index_entrycount(index)).map { position throws(LibGit2Error) in
                try LibGit2.checkCancellation()
                return git_index_get_byindex(index, position).flatMap { entry in
                    entry.pointee.path.map { String(cString: $0) }
                }
            }
            .compactMap(\.self)
        }
    }

    /// The path of each file of the work folder that the index does not hold
    /// and that the ignore rules do not exclude.
    ///
    /// - Returns: The paths relative to the work folder, in the order of
    ///   libgit2 (by path).
    /// - Throws: ``LibGit2Error`` when the status cannot be read.
    private func untrackedPaths() throws(LibGit2Error) -> [String] {
        try statusEntries(
            show: GIT_STATUS_SHOW_WORKDIR_ONLY, flags: Self.listingStatusFlags, copying: Self.untrackedPath(of:))
    }

    /// Copies the path of one status entry when the entry is an untracked
    /// file.
    ///
    /// - Parameter entry: The entry, which the status list owns.
    /// - Returns: The path, or `nil` when the entry is not an untracked file.
    private static func untrackedPath(of entry: git_status_entry) -> String? {
        guard entry.status.rawValue & GIT_STATUS_WT_NEW.rawValue != 0,
            let path = entry.index_to_workdir?.pointee.new_file.path
        else {
            return nil
        }
        return String(cString: path)
    }
}
