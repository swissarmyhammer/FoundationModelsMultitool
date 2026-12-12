// `FileWalker` — the shared search-root resolution and git-aware walk of
// the files capability.
//
// A behavioral port of `../FoundationModelsFileTool/Sources/FileTool/
// FileWalker.swift`, unchanged in behavior. The callers are `GlobEngine`
// (landed with the glob task, ^4cmvjqh), `FileChangeJournal` (through
// `canonicalDirectory`), and the `FileWalkerTests` suite; the sibling's
// `GrepEngine` consumer arrives with the grep task (^2j06zb7).
//
// eventplan.md § "Consolidation of the siblings": the glob and grep verbs
// resolve, bound, and enumerate a search root the same way, thus the steps
// they share live here one time rather than as copies.
//
// The git-aware listing reads the repository through the `LibGit2` layer in
// the process, and starts no `git` child process: in the App Sandbox the
// `/usr/bin/git` shim refuses to run, and a Mac with no developer tools has
// no git.

import Darwin
import Foundation
import Logging

/// The shared search-root resolution and git-aware walk behind the glob and grep engines.
///
/// Both engines resolve, bound, and enumerate a search root the same way,
/// thus the steps they share live here one time rather than as copies:
///
/// - **Root resolution** — ``resolveRequestedPath(_:in:validate:)`` turns a
///   requested `path` (or the session root, when absent) into a validated
///   URL, and ``boundDirectory(_:in:)`` refuses the filesystem root before
///   returning a canonical directory URL.
/// - **Enumeration** — when a repository is present and its ignore rules are
///   being honored, the git-aware listing is used: libgit2 reads the index
///   and the untracked files that the ignore rules do not exclude, in the
///   process (``LibGit2Repository/listedFiles()``). Thus ignored files — and,
///   crucially, whole ignored directories such as a `build/` tree — are
///   never descended into; otherwise a plain `FileManager` walk is used.
///   Each enumeration gives only regular files (see ``isRegularFile(_:)``).
/// - **Collect-filter-assemble** — ``walkAndFilter(walkRoot:sessionRoot:roots:respectGitIgnore:excludePatterns:deniedPaths:accept:build:)``
///   is the single loop that enumerates, computes the shown paths, skips the
///   files that the host ``ExcludePatterns`` exclude, applies a
///   caller-supplied acceptance predicate, and builds a caller-supplied
///   result type, thus neither engine hand-rolls that loop.
///
/// Sharing all of this in one place keeps the two engines byte identical and
/// means the "unscoped grep never touches the ignored `build/` directory"
/// fix and the firmlink-aware ``canonicalDirectory(_:)`` resolution live in
/// exactly one implementation.
///
/// The type is a pure namespace of stateless static helpers; it holds no
/// state and is never instantiated.
enum FileWalker {
    // MARK: Filesystem walk

    /// Enumerates the candidate files under a search root as absolute paths.
    ///
    /// When `respectGitIgnore` is set and `walkRoot` is inside the work
    /// folder of a git repository, the git-aware listing is used: libgit2
    /// reads the tracked files and the untracked files that the ignore rules
    /// do not exclude, in the process. Thus ignored files are skipped without
    /// hand-rolled gitignore parsing. Otherwise, and whenever libgit2 cannot
    /// read the listing or the directory is not in a work folder, a plain
    /// `FileManager` walk is used. Each of the two gives only the regular
    /// files that the folder holds now.
    ///
    /// A cancel of the task stops the git-aware listing. The function then
    /// gives no file and no plain walk, and writes no log record: the caller
    /// reads the cancel.
    ///
    /// The listing gives the folders of `walkRoot` only the names of the
    /// disk, the same as for a session folder (see
    /// ``collectFiles(walkRoot:sessionFolder:respectGitIgnore:)``).
    ///
    /// - Parameters:
    ///   - walkRoot: the canonical search root.
    ///   - respectGitIgnore: whether to prefer the git-aware listing.
    /// - Returns: the absolute paths of the candidate regular files; none
    ///   after a cancel of the git-aware listing.
    static func collectFiles(walkRoot: URL, respectGitIgnore: Bool) async -> [String] {
        await collectFiles(walkRoot: walkRoot, sessionFolder: walkRoot, respectGitIgnore: respectGitIgnore)
    }

    /// Enumerates the candidate files under a search root of a session as
    /// absolute paths.
    ///
    /// The rules are those of ``collectFiles(walkRoot:respectGitIgnore:)``.
    /// The git index can name the folders of `walkRoot` with another spelling
    /// than the disk. The listing joins such a spelling only for the folders
    /// below the session folder, and for the folders out of the session folder
    /// that do not hold it. It never joins a spelling of the session folder or
    /// of a folder that holds it.
    ///
    /// - Parameters:
    ///   - walkRoot: the canonical search root.
    ///   - sessionFolder: the canonical session folder.
    ///   - respectGitIgnore: whether to prefer the git-aware listing.
    /// - Returns: the absolute paths of the candidate regular files; none
    ///   after a cancel of the git-aware listing.
    static func collectFiles(walkRoot: URL, sessionFolder: URL, respectGitIgnore: Bool) async -> [String] {
        await candidateFiles(walkRoot: walkRoot, sessionFolder: sessionFolder, respectGitIgnore: respectGitIgnore)
            .map(\.absolutePath)
    }

    /// A candidate file of a walk.
    private struct CandidateFile: Sendable {
        /// The absolute path of the file on the disk.
        let absolutePath: String

        /// The path of the walk root relative to the work folder of the
        /// repository, as the git listing spells it, or `nil` for a file of
        /// the plain walk.
        let listedWalkRoot: String?
    }

    /// Enumerates the candidate files under a search root, with the spelling
    /// that the git listing gives to the search root.
    ///
    /// The rules are those of ``collectFiles(walkRoot:sessionFolder:respectGitIgnore:)``.
    ///
    /// - Parameters:
    ///   - walkRoot: the canonical search root.
    ///   - sessionFolder: the canonical session folder.
    ///   - respectGitIgnore: whether to prefer the git-aware listing.
    /// - Returns: the candidate regular files; none after a cancel of the
    ///   git-aware listing.
    private static func candidateFiles(
        walkRoot: URL, sessionFolder: URL, respectGitIgnore: Bool
    ) async -> [CandidateFile] {
        if respectGitIgnore, let listed = gitListedFiles(in: walkRoot, sessionFolder: sessionFolder) {
            return listed.map { item in
                CandidateFile(absolutePath: walkRoot.path + "/" + item.path, listedWalkRoot: item.folder)
            }
        }
        // A cancel stops the git listing. It is not a failure of the listing,
        // thus no plain walk follows it. The caller reads the cancel.
        if respectGitIgnore, Task.isCancelled { return [] }
        return enumeratedRegularFiles(under: walkRoot).map { path in
            CandidateFile(absolutePath: path, listedWalkRoot: nil)
        }
    }

    /// Walks the files under a root, keeps those the predicate accepts, and builds a result for each.
    ///
    /// Enumerates the candidate files under `walkRoot` via
    /// ``collectFiles(walkRoot:sessionFolder:respectGitIgnore:)``, computes each file's
    /// path relative to the walk root, offers the walk-relative pair to
    /// `accept`, skips a file that `excludePatterns` excludes, and — for the
    /// files that stay — hands the absolute path and the shown path to
    /// `build`, collecting the non-`nil` results in enumeration order.
    /// `build` may return `nil` to drop a file (for example when an attribute
    /// it needs cannot be read).
    ///
    /// The walk root can be in another root of the session, and it can hold
    /// the session folder. ``FilesGraphTreeRoot`` has the one rule for the
    /// shown path and for the host patterns, which the file tree of the
    /// `files` endpoint also uses. For a file of the git listing, the folders
    /// of the walk root below the root of the session that holds it have the
    /// spelling of the listing (``FilesGraphTreeRoot/named(asListed:)``). Thus
    /// a search of a folder gives the same path as a search with no path and
    /// as the tree, and the host patterns see that path.
    ///
    /// This is the single collect-filter-assemble loop both engines share:
    /// the enumeration, the two path computations, and the host exclude
    /// patterns live here one time, while each engine supplies its own
    /// acceptance predicate and its own result type through the closures.
    ///
    /// The host patterns go through ``ExcludePatterns`` here and not through
    /// the ignore rules of the repository, because an ignore rule applies to
    /// untracked files only, and the plain walk does not read the repository.
    /// Thus one matcher applies the host patterns to each walk.
    ///
    /// - Parameters:
    ///   - walkRoot: the canonical directory to enumerate.
    ///   - sessionRoot: the canonical session root. The shown path of a file in it
    ///     is relative to it, and the shown path of each other file is absolute.
    ///   - roots: the roots of the session. The shown path of a file out of
    ///     the session folder starts with the root that holds `walkRoot`.
    ///   - respectGitIgnore: whether a present repository's ignore rules are
    ///     honored. It does not turn off `excludePatterns`: the model sets
    ///     `respectGitIgnore` in a call, but the host patterns are the rule
    ///     of the host, and the model must not turn them off.
    ///   - excludePatterns: the host exclude patterns, matched against the
    ///     path relative to `sessionRoot`; they apply whatever
    ///     `respectGitIgnore` says, and they name no file outside `sessionRoot`.
    ///   - deniedPaths: the denied paths of the session, resolved for this
    ///     walk: the walk skips each file in one of them.
    ///   - accept: whether to keep a file, given its absolute path and its walk-relative path.
    ///   - build: builds a result from a kept file's absolute path and its
    ///     shown path (see ``FilesGraphTreeRoot/shownPath(of:)``), or `nil` to
    ///     drop it.
    /// - Returns: the built results, in enumeration order, and the denied
    ///   paths that held an accepted file.
    static func walkAndFilter<Element>(
        walkRoot: URL,
        sessionRoot: URL,
        roots: [URL],
        respectGitIgnore: Bool,
        excludePatterns: ExcludePatterns,
        deniedPaths: FilesDeniedPaths.Resolved,
        accept: (_ absolutePath: String, _ walkRelativePath: String) -> Bool,
        build: (_ absolutePath: String, _ shownPath: String) -> Element?
    ) async -> Walked<Element> {
        var results: [Element] = []
        let denied = await walkAndVisit(
            walkRoot: walkRoot, sessionRoot: sessionRoot, roots: roots, respectGitIgnore: respectGitIgnore,
            excludePatterns: excludePatterns, deniedPaths: deniedPaths, accept: accept
        ) { absolute, shownPath in
            if let element = build(absolute, shownPath) { results.append(element) }
        }
        return Walked(found: results, deniedPaths: denied)
    }

    /// What one walk found: the built results, and the denied paths that it
    /// skipped.
    struct Walked<Element> {
        /// The built results, in enumeration order.
        let found: [Element]

        /// Each denied path that held a file the walk accepted, one time, in
        /// the order of the walk (see ``FileWalker/shownDeniedPath(_:sessionRoot:)``).
        let deniedPaths: [String]
    }

    /// Walks the files under a root and gives each file that the predicate
    /// accepts to a visitor, one at a time.
    ///
    /// The rules are those of
    /// ``walkAndFilter(walkRoot:sessionRoot:roots:respectGitIgnore:excludePatterns:deniedPaths:accept:build:)``:
    /// the same enumeration, the same shown paths, and the same host exclude
    /// patterns. This walk keeps no list of results: the visitor gets each
    /// kept file in enumeration order, and keeps what it needs. Thus a caller
    /// that keeps a bounded part of the files (the page of a glob) holds no
    /// result for each file.
    ///
    /// - Parameters:
    ///   - walkRoot: the canonical directory to enumerate.
    ///   - sessionRoot: the canonical session root. The shown path of a file in it
    ///     is relative to it, and the shown path of each other file is absolute.
    ///   - roots: the roots of the session. The shown path of a file out of
    ///     the session folder starts with the root that holds `walkRoot`.
    ///   - respectGitIgnore: whether a present repository's ignore rules are
    ///     honored. It does not turn off `excludePatterns`.
    ///   - excludePatterns: the host exclude patterns, matched against the
    ///     path relative to `sessionRoot`.
    ///   - deniedPaths: the denied paths of the session, resolved for this
    ///     walk. The walk skips each file in one of them, after the host
    ///     patterns: a file that the patterns hide is not named.
    ///   - accept: whether to keep a file, given its absolute path and its walk-relative path.
    ///   - visit: gets a kept file's absolute path and its shown path (see
    ///     ``FilesGraphTreeRoot/shownPath(of:)``).
    /// - Returns: each denied path that held an accepted file, one time, in
    ///   the order of the walk (see ``shownDeniedPath(_:sessionRoot:)``).
    @discardableResult
    static func walkAndVisit(
        walkRoot: URL,
        sessionRoot: URL,
        roots: [URL],
        respectGitIgnore: Bool,
        excludePatterns: ExcludePatterns,
        deniedPaths: FilesDeniedPaths.Resolved,
        accept: (_ absolutePath: String, _ walkRelativePath: String) -> Bool,
        visit: (_ absolutePath: String, _ shownPath: String) -> Void
    ) async -> [String] {
        let holder = ([sessionRoot] + roots.map(canonicalDirectory)).first { root in
            relativePath(ofAbsolute: walkRoot.path, under: root.path) != nil
        }
        let root = FilesGraphTreeRoot(
            walkRoot, sessionFolder: sessionRoot, excluding: excludePatterns, denying: deniedPaths, heldBy: holder,
            joinsLetterCase: false)
        let files = await candidateFiles(
            walkRoot: walkRoot, sessionFolder: sessionRoot, respectGitIgnore: respectGitIgnore)
        var denied: [String] = []
        for file in files {
            let absolute = file.absolutePath
            guard let relativeToWalk = relativePath(ofAbsolute: absolute, under: walkRoot.path) else { continue }
            let fileRoot = root.named(asListed: file.listedWalkRoot)
            guard accept(absolute, relativeToWalk), !fileRoot.excludesByPatterns(file: relativeToWalk) else { continue }
            if let deniedPath = fileRoot.denial(of: relativeToWalk) {
                let shown = shownDeniedPath(deniedPath, sessionRoot: sessionRoot)
                if !denied.contains(shown) { denied.append(shown) }
                continue
            }
            visit(absolute, fileRoot.shownPath(of: relativeToWalk))
        }
        return denied
    }

    /// The path of a denied path that a search names: relative to the session
    /// root for a path in it, else absolute. A search names the denied path,
    /// and never a file in it.
    ///
    /// - Parameters:
    ///   - deniedPath: the physical path of the denied path.
    ///   - sessionRoot: the canonical session root.
    /// - Returns: the path.
    static func shownDeniedPath(_ deniedPath: String, sessionRoot: URL) -> String {
        guard let relative = relativePath(ofAbsolute: deniedPath, under: sessionRoot.path) else { return deniedPath }
        return relative.isEmpty ? sessionRootShownPath : relative
    }

    /// The path of the session root itself in the answer of a search.
    private static let sessionRootShownPath = "."

    /// The repository-listed files under a directory, or `nil` when no
    /// work folder of a repository holds it.
    ///
    /// Reads the listing of the repository that contains the directory
    /// through libgit2 in the process (``LibGit2Repository/listedFiles()``),
    /// and starts no child process. The listing holds the tracked files and
    /// the untracked files that the ignore rules do not exclude: the same
    /// files that the file listing of the git command line gives with
    /// `--cached --others --exclude-standard`. This
    /// function keeps the files below the directory, and makes each path
    /// relative to it. The index can have another letter case of the directory
    /// than the disk: ``FilesGraphHeldFolder`` has the rule. Each item keeps
    /// the spelling that the index gives to the directory. The listing joins no
    /// spelling of the session folder or of a folder that holds it: those
    /// folders need the text of the disk, as on the main branch. When two
    /// spellings of the directory give one path below it, the result has that
    /// path one time, with the first spelling. Two index paths that differ
    /// below the directory stay two items, also when the volume finds them
    /// equal.
    ///
    /// The function also keeps only the paths that are regular files of the
    /// work folder now (``isRegularFile(_:)``), the same as the plain walk.
    /// Thus a tracked file that the work folder no longer holds, a gitlink
    /// (the folder of a submodule), and a tracked symbolic link are not in
    /// the result, and the result does not change with the presence of a
    /// repository. For the same reason it has no file below a symbolic link:
    /// the index can have the files of a folder that is now a link, and the
    /// link can go out of the roots of the session.
    ///
    /// A folder outside a repository, a bare repository, a folder in the
    /// repository data (the `.git` folder), and a listing that libgit2 cannot
    /// read each give `nil`, thus the caller falls back to a plain walk.
    ///
    /// - Parameters:
    ///   - directory: the canonical directory to list.
    ///   - sessionFolder: the canonical session folder.
    /// - Returns: the items, each with its path relative to `directory` and
    ///   the path of `directory` relative to the work folder as the index
    ///   spells it, or `nil` when the caller must walk the directory.
    private static func gitListedFiles(in directory: URL, sessionFolder: URL) -> [FilesGraphListedItem]? {
        guard let repository = openRepository(containing: directory),
            let workDirectory = repository.workDirectory,
            let prefix = workFolderPrefix(of: directory, in: repository),
            let listed = readListing(of: repository)
        else {
            return nil
        }
        let exactDepth = exactDepth(of: directory, prefix: prefix, sessionFolder: sessionFolder)
        let folder = FilesGraphHeldFolder(prefix, under: workDirectory, exactDepth: exactDepth)
        // By the bytes: two paths that Swift calls equal can be two files of the repository.
        var known: Set<[UInt8]> = []
        let items = listed.compactMap(folder.listedItem(of:))
            .filter { item in known.insert(Array(item.path.utf8)).inserted }
        let links = Set(items.flatMap { item in FilesGraphTree.folders(holding: item.path) })
            .filter { folder in isSymbolicLink(directory.appendingPathComponent(folder, isDirectory: false)) }
        return items.filter { item in
            !item.path.isEmpty && isRegularFile(directory.appendingPathComponent(item.path))
                && links.isDisjoint(with: FilesGraphTree.folders(holding: item.path))
        }
    }

    /// The number of the first folders of a directory, relative to the work
    /// folder, that the git listing must name with the text of the disk.
    ///
    /// These are the session folder and each folder that holds it. A join of
    /// another spelling of such a folder by the case folding can join a name
    /// that the volume finds equal and the host patterns do not.
    ///
    /// - Parameters:
    ///   - directory: the canonical directory to list.
    ///   - prefix: the path of `directory` relative to the work folder.
    ///   - sessionFolder: the canonical session folder.
    /// - Returns: the number of the folders, from 0 to the number of the
    ///   folders of `prefix`.
    private static func exactDepth(of directory: URL, prefix: String, sessionFolder: URL) -> Int {
        let depth = pathComponents(prefix).count
        if relativePath(ofAbsolute: sessionFolder.path, under: directory.path) != nil {
            return depth
        }
        guard let below = relativePath(ofAbsolute: directory.path, under: sessionFolder.path) else {
            return 0
        }
        return max(depth - pathComponents(below).count, 0)
    }

    /// Whether a path names a symbolic link now.
    ///
    /// - Parameter url: the file URL to test.
    /// - Returns: `true` when the last part of the path is a symbolic link.
    private static func isSymbolicLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
    }

    /// Opens the repository that contains a directory, or gives `nil` when
    /// libgit2 cannot open one.
    ///
    /// A directory that no repository contains (``LibGit2Error/isNotFound``)
    /// is the usual case, and gives `nil` with no log record. Each other
    /// failure gives `nil` and an `error` log record, thus the caller uses
    /// the plain walk and a developer can see why.
    ///
    /// - Parameter directory: the canonical directory to start the search at.
    /// - Returns: the open repository, or `nil` when the caller must walk the
    ///   directory.
    static func openRepository(containing directory: URL) -> LibGit2Repository? {
        do {
            return try LibGit2Repository(discoveringFrom: directory)
        } catch {
            if !error.isNotFound { logListingFailure(error) }
            return nil
        }
    }

    /// The listing of a repository, or `nil` when libgit2 cannot read it.
    ///
    /// libgit2 opened the repository, thus a failure to read the index or
    /// the status is unexpected. It gives `nil` and an `error` log record,
    /// thus the caller uses the plain walk and a developer can see why.
    ///
    /// - Parameter repository: the open repository.
    /// - Returns: the paths relative to the work folder, or `nil` when the
    ///   caller must walk the directory.
    private static func readListing(of repository: LibGit2Repository) -> [String]? {
        do {
            return try repository.listedFiles()
        } catch {
            if !error.isCancelled { logListingFailure(error) }
            return nil
        }
    }

    /// Writes the `error` log record of a git-aware listing that libgit2
    /// could not give.
    ///
    /// The record holds the type and the code of the error, and not its
    /// text, because the text can name a path of the user.
    ///
    /// - Parameter error: the libgit2 failure.
    private static func logListingFailure(_ error: LibGit2Error) {
        MultitoolTelemetry.logger.log(
            .fileListingReadFailed, level: .error, metadata: MultitoolTelemetry.errorMetadata(of: error))
    }

    /// The path of a directory relative to the work folder of a repository,
    /// or `nil` when the repository has no work folder or the work folder
    /// does not hold the directory.
    ///
    /// libgit2 gives real paths (`/private/var/...` on macOS), thus each
    /// side of the comparison goes through ``resolvedPath(_:)``. A directory
    /// in the repository data is in no work folder, also when the repository
    /// data is below the work folder.
    ///
    /// - Parameters:
    ///   - directory: the directory to find in the work folder.
    ///   - repository: the open repository.
    /// - Returns: the relative path (empty for the work folder itself), or
    ///   `nil` when no work folder of `repository` holds `directory`.
    static func workFolderPrefix(of directory: URL, in repository: LibGit2Repository) -> String? {
        guard let workDirectory = repository.workDirectory else { return nil }
        let resolvedDirectory = resolvedPath(directory.path)
        let repositoryData = resolvedPath(repository.repositoryDirectory.path)
        guard relativePath(ofAbsolute: resolvedDirectory, under: repositoryData) == nil else { return nil }
        return relativePath(ofAbsolute: resolvedDirectory, under: resolvedPath(workDirectory.path))
    }

    /// The work folder of the nearest repository that contains a folder, when
    /// that work folder is below a root.
    ///
    /// - Parameters:
    ///   - folder: the path of the folder, relative to `root`.
    ///   - root: the canonical root.
    /// - Returns: the path of the work folder, relative to `root`. It is empty
    ///   when the nearest repository contains the root also. It is `nil` when
    ///   no work folder of a repository that opens holds the folder: no
    ///   repository contains the folder, or its `.git` entry gives no
    ///   repository. The search verbs then use the plain walk of the folder.
    static func innerRepository(containing folder: String, under root: URL) -> String? {
        let directory = root.appendingPathComponent(folder, isDirectory: true)
        guard let repository = openRepository(containing: directory),
            let prefix = workFolderPrefix(of: directory, in: repository)
        else {
            return nil
        }
        let components = pathComponents(folder)
        return components.prefix(max(components.count - pathComponents(prefix).count, 0)).joined(separator: "/")
    }

    /// The absolute paths of the regular files under a directory, walked recursively.
    ///
    /// Directories are traversed but only regular files are returned
    /// (``isRegularFile(_:)``), thus the result is directly comparable to the
    /// git-aware listing, which applies the same test.
    ///
    /// - Parameter root: the canonical search root to walk.
    /// - Returns: the absolute paths of the regular files found.
    private static func enumeratedRegularFiles(under root: URL) -> [String] {
        guard
            let enumerator = FileManager.default.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [],
                errorHandler: nil
            )
        else {
            return []
        }
        var paths: [String] = []
        for case let url as URL in enumerator where isRegularFile(url) {
            paths.append(url.path)
        }
        return paths
    }

    // MARK: Folders

    /// The entry that makes a folder the work folder of a repository.
    private static let repositoryEntry = ".git"

    /// The character that starts the name of a hidden entry.
    private static let hiddenPrefix = "."

    /// Whether a path has a hidden component.
    ///
    /// - Parameter path: the relative path to test.
    /// - Returns: `true` when a component starts with a dot.
    static func isHidden(_ path: String) -> Bool {
        pathComponents(path).contains { $0.hasPrefix(hiddenPrefix) }
    }

    /// The folders under a directory, as paths relative to it.
    ///
    /// The result holds each folder that no rule excludes, whatever the folder
    /// holds. Thus a folder goes out of the result only when it goes away or
    /// when a rule excludes it, and not when an entry that a file walk does
    /// not give is written into it. The rules exclude a hidden folder, a
    /// folder that `isExcluded` excludes, a folder that the ignore rules
    /// of git exclude, and each folder in one of these. A symbolic link is not
    /// a folder.
    ///
    /// In the work folder of a repository, the result holds the folder of
    /// another repository, and no folder in it, the same as the git-aware
    /// listing gives no file in it. The result holds a folder that cannot be
    /// read, and no folder in it.
    ///
    /// - Parameters:
    ///   - root: the canonical directory to walk. It is not in the result.
    ///   - isExcluded: whether the host exclude patterns exclude a folder,
    ///     given its path relative to `root`.
    /// - Returns: the paths relative to `root`, in no fixed order.
    static func folders(under root: URL, isExcluded: (_ folder: String) -> Bool) -> [String] {
        let repository = openRepository(containing: root)
        let prefix = repository.flatMap { workFolderPrefix(of: root, in: $0) }
        var pending = visibleFolders(in: root, at: "")
        var folders: [String] = []
        while let folder = pending.popLast() {
            guard !isExcluded(folder),
                !isIgnored(folder, under: prefix, in: repository)
            else { continue }
            folders.append(folder)
            let url = root.appendingPathComponent(folder, isDirectory: true)
            if prefix != nil, FileManager.default.fileExists(atPath: url.appendingPathComponent(repositoryEntry).path) {
                continue
            }
            pending += visibleFolders(in: url, at: folder + "/")
        }
        return folders
    }

    /// Reads the folders that a folder holds, with no hidden folder and no
    /// symbolic link.
    ///
    /// - Parameters:
    ///   - folder: the folder to read.
    ///   - pathPrefix: the text before the name of an entry in its path.
    /// - Returns: the path of each folder. A folder that cannot be read gives
    ///   none, the same as in the plain file walk.
    private static func visibleFolders(in folder: URL, at pathPrefix: String) -> [String] {
        let entries = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey])
        return (entries ?? [])
            .filter { entry in
                !entry.lastPathComponent.hasPrefix(hiddenPrefix)
                    && (try? entry.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
            }
            .map { entry in pathPrefix + entry.lastPathComponent }
    }

    /// Whether the ignore rules of a repository exclude a folder.
    ///
    /// - Parameters:
    ///   - folder: the path of the folder, relative to the walked directory.
    ///   - prefix: the path of the walked directory relative to the work
    ///     folder, or `nil` when no work folder holds it.
    ///   - repository: the open repository, or `nil` for none.
    /// - Returns: `true` when the rules exclude the folder, and also when
    ///   libgit2 cannot read the rules: the failure goes to the log, and the
    ///   walk shows no folder that can be ignored. `false` outside a
    ///   repository.
    private static func isIgnored(
        _ folder: String, under prefix: String?, in repository: LibGit2Repository?
    ) -> Bool {
        guard let repository, let prefix else { return false }
        do {
            return try repository.ignores(folder: prefix.isEmpty ? folder : prefix + "/" + folder)
        } catch {
            logListingFailure(error)
            return true
        }
    }

    /// Whether a path names a regular file now.
    ///
    /// The test does not follow a symbolic link: a link is not a regular
    /// file, also when it points at one. A path with no entry, and a path
    /// whose attributes cannot be read, are not regular files. The plain walk
    /// and the git-aware listing both apply this test, thus the two give the
    /// same kind of entry.
    ///
    /// - Parameter url: the file URL to test.
    /// - Returns: `true` when the path names a regular file.
    private static func isRegularFile(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
    }

    // MARK: Filesystem probes

    /// The canonical directory URL for a path, with symlinks fully resolved.
    ///
    /// Uses `realpath`, which resolves the firmlinks (`/var`, `/tmp`) that
    /// `URL.resolvingSymlinksInPath()` leaves untouched, thus the returned
    /// prefix matches the paths a `FileManager` enumerator yields. Falls
    /// back to the input URL when the path cannot be resolved (for example a
    /// nonexistent directory, which the caller rejects separately).
    ///
    /// - Parameter url: the directory URL to canonicalize.
    /// - Returns: the canonical directory URL, or `url` when `realpath` fails.
    static func canonicalDirectory(_ url: URL) -> URL {
        guard let resolved = realpath(url.path, nil) else { return url }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved), isDirectory: true)
    }

    /// Whether a path names an existing directory.
    ///
    /// - Parameter path: the path to test.
    /// - Returns: `true` when the path exists and is a directory.
    static func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    // MARK: Relative paths

    /// The path of `absolute` relative to `root`, or `nil` when it is not under `root`.
    ///
    /// Compares the two paths component-wise (not as string prefixes), thus
    /// `/foobar` is not considered inside `/foo`, and rejoins the remaining
    /// components with `/`.
    ///
    /// - Parameters:
    ///   - absolute: the absolute path to relativize.
    ///   - root: the absolute root the path should be under.
    /// - Returns: the relative path, or `nil` when `absolute` is not under `root`.
    static func relativePath(ofAbsolute absolute: String, under root: String) -> String? {
        let rootComponents = pathComponents(root)
        let absoluteComponents = pathComponents(absolute)
        guard absoluteComponents.count >= rootComponents.count else { return nil }
        guard Array(absoluteComponents.prefix(rootComponents.count)) == rootComponents else { return nil }
        return absoluteComponents.dropFirst(rootComponents.count).joined(separator: "/")
    }

    /// The non-empty path components of a path (leading, trailing, and repeated slashes dropped).
    ///
    /// - Parameter path: the path to split.
    /// - Returns: the path's non-empty components.
    private static func pathComponents(_ path: String) -> [String] {
        path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    }

    // MARK: Search-root resolution

    /// Resolves a requested path (or the session root) to a validated URL.
    ///
    /// A given `path` is validated through `validate` — each engine supplies
    /// its own validation (`PathGuard.validate(_:for:)` scoped to a
    /// directory for the glob engine, `PathGuard.validatePath(_:)` for the
    /// grep engine) — while an absent `path` resolves to the session root
    /// without validation. This is the
    /// optional-path-resolution-with-session-root-fallback step both engines
    /// share before their per-engine directory-versus-file handling
    /// diverges.
    ///
    /// - Parameters:
    ///   - path: the requested path, or `nil` for the session root.
    ///   - context: the shared session context supplying the session root.
    ///   - validate: validates a non-`nil` path to a resolved URL, or a violation.
    /// - Returns: `.success` with the resolved URL, or `.failure` with a
    ///   corrective ``PathViolation``.
    static func resolveRequestedPath(
        _ path: String?,
        in context: FileContext,
        validate: (String) -> Result<URL, PathViolation>
    ) -> Result<URL, PathViolation> {
        guard let path else { return .success(context.root) }
        return validate(path)
    }

    /// Refuses the filesystem root, then returns the resolved path's canonical directory URL.
    ///
    /// The shared tail of both engines' directory handling: the filesystem
    /// root is refused through the context's ``PathGuard`` (a
    /// whole-filesystem walk is never allowed), and the surviving path is
    /// canonicalized as a directory, thus the walk and the session-relative
    /// paths share one prefix model.
    ///
    /// - Parameters:
    ///   - resolved: the resolved directory URL to bound and canonicalize.
    ///   - context: the shared session context supplying the path guard.
    /// - Returns: `.success` with the canonical directory URL, or `.failure`
    ///   with a corrective ``PathViolation``.
    static func boundDirectory(_ resolved: URL, in context: FileContext) -> Result<URL, PathViolation> {
        if case .failure(let violation) = context.pathGuard.rejectFilesystemRoot(resolved.path) {
            return .failure(violation)
        }
        return .success(canonicalDirectory(resolved))
    }
}
