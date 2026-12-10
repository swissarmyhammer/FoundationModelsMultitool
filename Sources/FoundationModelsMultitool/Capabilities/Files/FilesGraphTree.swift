// The file tree of the `files` GraphQL endpoint (MT-11): each file, folder
// and package of a session folder, with what a change of the item changes.
//
// The tree is the walk of `FolderFiles`: in a repository libgit2 reads the
// tracked files and the untracked files that the ignore rules do not exclude,
// in the process, and outside a repository a plain walk is used. The walk
// gives no hidden path, no symbolic link and no `.git` file. The tree then
// drops each file that a host exclude pattern names, so a client sees no file
// that the search verbs of the model skip. The patterns are relative to the
// session folder, also when the tree is that of another root of the session.
// The search verbs use the same rule. A package (for example an `.rtfd`
// document or an `.app` bundle) is one leaf, as the Finder shows it. The tree
// has each folder that holds a leaf, and each folder that the same rules do not
// exclude, whatever it holds. Thus a new folder and the remove of a folder are
// each a change of the tree, and a write that the tree does not show changes no
// folder of the tree.

import Foundation

/// The kind of an item of the file tree.
enum FilesGraphKind: String, Codable, CaseIterable, Sendable {
    /// A regular file.
    case file = "FILE"

    /// A folder that is not a package. It can hold no item of the tree.
    case folder = "FOLDER"

    /// A folder that the system shows as one file, for example an `.rtfd`
    /// document. The tree holds none of its files.
    case package = "PACKAGE"
}

/// One item of the file tree, and what a change of the item changes.
struct FilesGraphItem: Equatable, Sendable {
    /// The path of the item, relative to the root of the tree.
    let path: String

    /// The kind of the item.
    let kind: FilesGraphKind

    /// The size of a file in bytes, or `nil` for a folder and a package.
    ///
    /// Read by the synthesized `Equatable` conformance, which the change feed
    /// uses to find a changed file; periphery sees no caller.
    // periphery:ignore
    let size: Int?

    /// The time of the last change of the content of a file or a package, or
    /// `nil` for a folder.
    ///
    /// Read by the synthesized `Equatable` conformance, which the change feed
    /// uses to find a changed file; periphery sees no caller.
    // periphery:ignore
    let modifiedAt: Date?
}

/// The root of a file tree or of a search: the session folder, a folder in it,
/// or a folder in another root of the session, which can hold the session
/// folder.
///
/// The paths of the tree are relative to the root. The host exclude patterns
/// are relative to the session folder, so they name no item outside it, the
/// same as in the `list` verb. The denied paths of the host are absolute, and
/// the tree excludes each item in one of them (``FilesDeniedPaths``).
struct FilesGraphTreeRoot: Sendable {
    /// The canonical root.
    let url: URL

    /// The host exclude patterns of the files capability.
    private let excludePatterns: ExcludePatterns

    /// The denied paths of the files capability, resolved for this tree.
    private let deniedPaths: FilesDeniedPaths.Resolved

    /// The path of the root relative to the session folder, or `nil` when the
    /// session folder does not hold the root. It is empty for the session
    /// folder itself.
    private var pathInSession: String?

    /// The canonical session folder.
    let session: URL

    /// The path of the session folder relative to the root, as the disk names
    /// it, or `nil` when the root does not hold the session folder.
    private let sessionInRoot: String?

    /// Whether a name of the session folder with another letter case joins
    /// the session folder (see ``init(_:sessionFolder:excluding:heldBy:joinsLetterCase:)``).
    private let joinsLetterCase: Bool

    /// The name of the session folder in the root, for a join with another
    /// letter case of it, or `nil` when the tree joins no other spelling.
    private let sessionNames: FilesGraphFolderNames?

    /// The number of the folders from the root of the session that holds the
    /// root to the root. It is 0 when the root is a root of the session.
    private let depthBelowRoot: Int

    /// The path that the shown path of an item out of the session folder
    /// starts with.
    private var shownRootPath: String

    /// Makes the root of a tree.
    ///
    /// - Parameters:
    ///   - folder: The root.
    ///   - sessionFolder: The session folder.
    ///   - excludePatterns: The host exclude patterns of the files capability.
    ///   - deniedPaths: The denied paths of the files capability, resolved
    ///     for this tree (``PathGuard/resolvedDeniedPaths()``).
    ///   - holder: The canonical root of the session that holds `folder`, or
    ///     `nil` when no root is given: `folder` is a root of the session, or
    ///     the root of an inner repository that ``root(at:)`` makes. Only
    ///     `walkAndFilter` reads it, for the shown path of a file in another
    ///     root; the resolver of the `files` endpoint uses the outer root.
    ///   - joinsLetterCase: Whether a path whose first folders are the session
    ///     folder on the disk, with another letter case, is in the session
    ///     folder. The tree of the `files` endpoint joins it, as on the main
    ///     branch. The search verbs do not join it, as on the main branch.
    init(
        _ folder: URL, sessionFolder: URL, excluding excludePatterns: ExcludePatterns,
        denying deniedPaths: FilesDeniedPaths.Resolved, heldBy holder: URL? = nil, joinsLetterCase: Bool = true
    ) {
        url = FileWalker.canonicalDirectory(folder)
        self.excludePatterns = excludePatterns
        self.deniedPaths = deniedPaths
        session = FileWalker.canonicalDirectory(sessionFolder)
        pathInSession = FileWalker.relativePath(ofAbsolute: url.path, under: session.path)
        sessionInRoot = FileWalker.relativePath(ofAbsolute: session.path, under: url.path)
        self.joinsLetterCase = joinsLetterCase
        sessionNames = joinsLetterCase ? sessionInRoot.map { path in FilesGraphFolderNames([path]) } : nil
        let pathInHolder = holder.flatMap { [url] holder in
            FileWalker.relativePath(ofAbsolute: url.path, under: holder.path)
        }
        depthBelowRoot = pathInHolder.map { path in path.split(separator: "/").count } ?? 0
        shownRootPath = url.path
    }

    /// Whether the root holds the session folder below it. The path that a
    /// client sees of an item in the session folder is then relative to the
    /// session folder, and the path of each other item is absolute, so the
    /// order of these paths is not the order of the paths below the root.
    var holdsTheSessionFolder: Bool {
        !(sessionInRoot?.isEmpty ?? true)
    }

    /// The root for a folder of this root, with the same session folder, the
    /// same host patterns and the same denied paths.
    ///
    /// - Parameter path: The path of the folder, relative to this root.
    /// - Returns: The root.
    func root(at path: String) -> FilesGraphTreeRoot {
        FilesGraphTreeRoot(
            url.appendingPathComponent(path, isDirectory: true), sessionFolder: session, excluding: excludePatterns,
            denying: deniedPaths, joinsLetterCase: joinsLetterCase)
    }

    /// The same root, with the name that a list of the files gives to the root.
    ///
    /// The list names the root by its path relative to the work folder of the
    /// repository. The git index can give a folder of this path another
    /// spelling than the disk. In the session folder, this function takes the
    /// spelling of the list for each folder that is below the work folder and
    /// in the session folder. Out of the session folder, it takes the spelling
    /// of the list for each folder that is below the work folder and below the
    /// root of the session that holds the root. Thus the shown path and the
    /// host patterns see the spelling of the list, the same as for the tree and
    /// for a search with no path.
    ///
    /// - Parameter listedPath: The path of the root relative to the work folder,
    ///   as the list names it, or `nil` when no list names the root.
    /// - Returns: The root.
    func named(asListed listedPath: String?) -> FilesGraphTreeRoot {
        guard let listedPath else { return self }
        let listedFolders = listedPath.split(separator: "/")
        var named = self
        if let pathInSession {
            named.pathInSession = Self.replacingEnd(of: pathInSession, by: listedFolders, upTo: Int.max)
        } else {
            named.shownRootPath = "/" + Self.replacingEnd(of: url.path, by: listedFolders, upTo: depthBelowRoot)
        }
        return named
    }

    /// Replaces the last folders of a path by the last folders of another path.
    ///
    /// - Parameters:
    ///   - path: The path.
    ///   - folders: The folders of the other path.
    ///   - limit: The largest number of the folders to replace.
    /// - Returns: The path, with no slash at its start.
    private static func replacingEnd(of path: String, by folders: [Substring], upTo limit: Int) -> String {
        let ownFolders = path.split(separator: "/")
        let count = min(ownFolders.count, folders.count, limit)
        return (ownFolders.dropLast(count) + folders.suffix(count)).joined(separator: "/")
    }

    /// The path of an item relative to the session folder.
    ///
    /// An item of a root that holds the session folder is in the session folder
    /// when its path starts with the name of the session folder as the disk
    /// names it. When the root joins the letter case, a name that differs only
    /// in the letter case and that is the same folder on the disk also starts
    /// the session folder (the rule of ``FilesGraphFolderNames``).
    ///
    /// - Parameter path: The path of the item, relative to the root.
    /// - Returns: The path, empty for the session folder, or `nil` for an item
    ///   that is not in the session folder.
    func sessionPath(of path: String) -> String? {
        if let pathInSession {
            return pathInSession.isEmpty ? path : pathInSession + "/" + path
        }
        guard let sessionInRoot else { return nil }
        if let exact = FileWalker.relativePath(ofAbsolute: path, under: sessionInRoot) { return exact }
        let depth = sessionInRoot.split(separator: "/").count
        let components = path.split(separator: "/")
        let start = components.prefix(depth).joined(separator: "/")
        let name = sessionNames?.name(of: start, expecting: sessionInRoot) { first, second in
            FilesGraphTree.isSameFolder(first, second, under: url)
        }
        return name.map { _ in components.dropFirst(depth).joined(separator: "/") }
    }

    /// Tells if the path of an item names the session folder with another
    /// spelling than the disk.
    ///
    /// The volume finds the two names equal, but the host patterns do not
    /// always find them equal. Thus such an item is not shown.
    ///
    /// - Parameter path: The path of the item, relative to the root.
    /// - Returns: `true` when the first folders of the path are the session
    ///   folder on the disk and their text is not its text.
    private func namesTheSessionFolderWithAnotherSpelling(_ path: String) -> Bool {
        guard let sessionInRoot, sessionPath(of: path) == nil else { return false }
        let depth = sessionInRoot.split(separator: "/").count
        let components = path.split(separator: "/")
        guard components.count >= depth else { return false }
        return FilesGraphTree.isSameFolder(components.prefix(depth).joined(separator: "/"), sessionInRoot, under: url)
    }

    /// The path of an item that the caller of a search or of the tree sees.
    ///
    /// - Parameter path: The path of the item, relative to the root.
    /// - Returns: The path relative to the session folder, empty for the
    ///   session folder, or the absolute path of an item that is not in the
    ///   session folder.
    func shownPath(of path: String) -> String {
        sessionPath(of: path) ?? shownRootPath + "/" + path
    }

    /// Tells if the tree excludes a file: the host exclude patterns exclude
    /// it, or a denied path holds it.
    ///
    /// - Parameter path: The path of the file, relative to the root.
    /// - Returns: `true` for an excluded file of the session folder, for a
    ///   file whose path names the session folder with another spelling than
    ///   the disk, and for a file in a denied path.
    func excludes(file path: String) -> Bool {
        excludesByPatterns(file: path) || denial(of: path) != nil
    }

    /// Tells if the host exclude patterns exclude a file. A search walk reads
    /// this before ``denial(of:)``, so it names no denied path that the
    /// patterns hide.
    ///
    /// - Parameter path: The path of the file, relative to the root.
    /// - Returns: `true` for an excluded file of the session folder, and for a
    ///   file whose path names the session folder with another spelling than
    ///   the disk.
    func excludesByPatterns(file path: String) -> Bool {
        namesTheSessionFolderWithAnotherSpelling(path)
            || (sessionPath(of: path).map(excludePatterns.excludes(relativePath:)) ?? false)
    }

    /// Tells if the tree excludes a folder: the host exclude patterns exclude
    /// it, or a denied path holds it.
    ///
    /// - Parameter path: The path of the folder, relative to the root.
    /// - Returns: `true` for an excluded folder of the session folder, for a
    ///   folder whose path names the session folder with another spelling
    ///   than the disk, and for a folder in a denied path.
    func excludes(folder path: String) -> Bool {
        namesTheSessionFolderWithAnotherSpelling(path)
            || (sessionPath(of: path).map(excludePatterns.excludes(folderPath:)) ?? false)
            || denial(of: path) != nil
    }

    /// The denied path that holds an item, or `nil` when the item is open.
    ///
    /// - Parameter path: The path of the item, relative to the root.
    /// - Returns: The physical path of the denied path.
    func denial(of path: String) -> String? {
        deniedPaths.isEmpty ? nil : deniedPaths.denial(of: url.appendingPathComponent(path, isDirectory: false).path)
    }
}

/// The names of some folders, with the one rule that finds a folder by another
/// letter case of its name.
struct FilesGraphFolderNames: Sendable {
    /// The paths of the folders, by the path without its letter case.
    private let byFoldedName: [String: [String]]

    /// Makes the names.
    ///
    /// - Parameter paths: The paths of the folders. The first path that fits
    ///   wins.
    init(_ paths: [String]) {
        byFoldedName = Dictionary(grouping: paths, by: Self.foldedName(of:))
    }

    /// Finds the name of a folder.
    ///
    /// - Parameters:
    ///   - folder: The path of the folder on the disk.
    ///   - expected: The path that wins when it is one of the names. It differs
    ///     from `folder` at most in the letter case.
    ///   - isSameFolder: Tells if two paths are one folder on the disk. The
    ///     function asks only for two names that differ only in the letter
    ///     case, because on some volumes they are two folders.
    /// - Returns: The name, or `nil` when no name is the name of the folder.
    func name(of folder: String, expecting expected: String, isSameFolder: (String, String) -> Bool) -> String? {
        let names = byFoldedName[Self.foldedName(of: folder)] ?? []
        return names.first { $0 == expected } ?? names.first { isSameFolder($0, folder) }
    }

    /// The name of a folder without its letter case.
    ///
    /// - Parameter path: The path of the folder.
    /// - Returns: The path that is equal for two names that differ only in the
    ///   letter case.
    private static func foldedName(of path: String) -> String {
        path.folding(options: .caseInsensitive, locale: nil)
    }
}

/// A folder below a root, which finds its items in a list of paths also when
/// the list has another letter case of the folder than the disk.
///
/// The first folders of the path can need the text of the disk: the list then
/// names them with no other spelling.
struct FilesGraphHeldFolder: Sendable {
    /// The canonical root.
    private let root: URL

    /// The number of the folders from the root to the folder.
    private let depth: Int

    /// The first folders of the path, which the list must name with the text
    /// of the disk.
    private let exactFolders: [Substring]

    /// The name of the folder.
    private let names: FilesGraphFolderNames

    /// Makes the folder.
    ///
    /// - Parameters:
    ///   - path: The path of the folder on the disk, relative to the root. It
    ///     is empty for the root itself.
    ///   - root: The canonical root.
    ///   - exactDepth: The number of the first folders of `path` that the list
    ///     must name with the text of the disk.
    init(_ path: String, under root: URL, exactDepth: Int) {
        self.root = root
        let folders = path.split(separator: "/")
        depth = folders.count
        exactFolders = Array(folders.prefix(exactDepth))
        names = FilesGraphFolderNames([path])
    }

    /// An item of the folder, with the name that its path gives to the folder.
    ///
    /// - Parameter path: The path of the item, relative to the root.
    /// - Returns: The item, or `nil` for an item that is not in the folder.
    func listedItem(of path: String) -> FilesGraphListedItem? {
        let components = path.split(separator: "/")
        guard Array(components.prefix(exactFolders.count)) == exactFolders else { return nil }
        let start = components.prefix(depth).joined(separator: "/")
        let name = names.name(of: start, expecting: start) { first, second in
            FilesGraphTree.isSameFolder(first, second, under: root)
        }
        return name.map { _ in
            FilesGraphListedItem(folder: start, path: components.dropFirst(depth).joined(separator: "/"))
        }
    }
}

/// An item of a list of paths, in a folder that the list can spell with
/// another letter case than the disk.
struct FilesGraphListedItem: Sendable {
    /// The path of the folder relative to the root, as the list spells it.
    let folder: String

    /// The path of the item relative to the folder, as the list spells it. It
    /// is empty for the folder itself.
    let path: String
}

/// Reads the file tree of a root.
enum FilesGraphTree {
    /// Reads the items of the tree under a root.
    ///
    /// - Parameter root: The root, with the host exclude patterns.
    /// - Returns: Each item, in path order. A folder that does not exist gives
    ///   no item.
    static func items(under root: FilesGraphTreeRoot) async -> [FilesGraphItem] {
        let canonicalRoot = root.url
        let files = await FolderFiles.list(in: canonicalRoot, sessionFolder: root.session)
            .filter { path in !root.excludes(file: path) }
        var packages = PackageFinder(root: canonicalRoot)
        let fileLeaves = files.map { path in packages.leaf(of: path) }
        let walkedFolders = FileWalker.folders(under: canonicalRoot, isExcluded: root.excludes(folder:))
        let namedFolders = namedAsListed(walkedFolders, files: files) { first, second in
            isSameFolder(first, second, under: canonicalRoot)
        }
        // A folder in a package gives the outer package, so it is not a folder
        // of the tree.
        let examinedFolders = namedFolders.map { path in (path: path, package: packages.package(at: path)) }
        let (leaves, folders) = joined(
            leaves: Set(fileLeaves + examinedFolders.compactMap(\.package)),
            folders: Set(examinedFolders.filter { $0.package == nil }.map(\.path)))
        let leafItems = leaves.map { path in
            item(at: path, kind: packages.isPackage(path) ? .package : .file, under: canonicalRoot)
        }
        let folderItems = folders.map { path in
            FilesGraphItem(path: path, kind: .folder, size: nil, modifiedAt: nil)
        }
        return (leafItems + folderItems).sorted { $0.path < $1.path }
    }

    /// Reads the items of the tree below one folder.
    ///
    /// The nearest repository that contains the folder gives the list of the
    /// files and the ignore rules, the same as for the search verbs. When its
    /// work folder is below the root, the function reads the tree of that work
    /// folder, and else the tree of the root. It then keeps the items that the
    /// folder holds. Thus a folder that this tree does not show, for example a
    /// hidden folder, an ignored folder or a package, gives the items that the
    /// tree has below it, and that is no item for most of them. A work folder in
    /// a hidden folder, in a package or in an excluded folder gives no item.
    /// When the repository of the folder does not open, for example for a
    /// `.git` file that points to an absent folder, the function reads the
    /// tree of the folder with the plain walk, the same as the search verbs.
    ///
    /// The tree can give the folder another name than the disk: see
    /// ``namedAsListed(_:files:isSameFolder:)``. The name of the tree stays.
    ///
    /// - Parameters:
    ///   - folder: The path of the folder, relative to the root. An empty path
    ///     is the root.
    ///   - root: The root, with the host exclude patterns.
    /// - Returns: Each item, in path order, with its path relative to the root.
    static func items(below folder: String, under root: FilesGraphTreeRoot) async -> [FilesGraphItem] {
        guard let start = repositoryFolder(of: folder, under: root) else {
            return []
        }
        guard start.repository.isEmpty else {
            return await items(below: start.folder, inRepository: start.repository, under: root)
        }
        let tree = await items(under: root)
        guard !folder.isEmpty else {
            return tree
        }
        let shown = FilesGraphFolderNames(tree.filter { $0.kind == .folder }.map(\.path))
        let name = shown.name(of: folder, expecting: folder) { first, second in
            isSameFolder(first, second, under: root.url)
        }
        guard let name else {
            return []
        }
        return tree.filter { item in folders(holding: item.path).contains(name) }
    }

    /// Reads the items below one folder of another repository below the root.
    ///
    /// - Parameters:
    ///   - folder: The path of the folder, relative to the work folder.
    ///   - repository: The path of the work folder, relative to the root.
    ///   - root: The root, with the host exclude patterns.
    /// - Returns: Each item, in path order, with its path relative to the root.
    private static func items(
        below folder: String, inRepository repository: String, under root: FilesGraphTreeRoot
    ) async -> [FilesGraphItem] {
        await items(below: folder, under: root.root(at: repository)).map { item in
            FilesGraphItem(
                path: repository + "/" + item.path, kind: item.kind, size: item.size, modifiedAt: item.modifiedAt)
        }
    }

    /// Finds the repository whose tree gives the items below a folder.
    ///
    /// The nearest repository that contains the folder gives the list of the
    /// files and the ignore rules, the same as for the search verbs. When its
    /// work folder is below the root, the tree is that of the work folder. A
    /// repository that does not open gives the plain walk of the folder. A
    /// work folder in a hidden folder, in a package or in an excluded folder
    /// gives no item.
    ///
    /// - Parameters:
    ///   - folder: The path of the folder, relative to the root. An empty path
    ///     is the root.
    ///   - root: The root, with the host exclude patterns.
    /// - Returns: The path of the work folder relative to the root (empty for
    ///   the tree of the root), and the path of the folder relative to that
    ///   work folder; or `nil` when the folder gives no item.
    static func repositoryFolder(
        of folder: String, under root: FilesGraphTreeRoot
    ) -> (repository: String, folder: String)? {
        let found = folder.isEmpty ? "" : FileWalker.innerRepository(containing: folder, under: root.url)
        // A repository that does not open gives the plain walk of the folder.
        let repository = found ?? folder
        guard !repository.isEmpty else {
            return ("", folder)
        }
        var packages = PackageFinder(root: root.url)
        guard !FileWalker.isHidden(repository), !root.excludes(folder: repository),
            packages.package(at: repository) == nil
        else {
            return nil
        }
        return (repository, String(folder.dropFirst(repository.count + 1)))
    }

    /// Gives each folder of the walk the name that the list of the files gives
    /// to the same folder.
    ///
    /// The list has the names of the git index for the tracked files, and the
    /// walk has the names of the disk. On a volume that ignores the letter
    /// case, the index can have `docs/a.txt` while the disk has `Docs`. The
    /// two names are one folder, and the name of the list stays, so the id of
    /// a file starts with the id of its folder. A folder that the list does
    /// not have gets the name of its parent folder in the same way.
    ///
    /// The text form of a name is also the form of the list: Swift compares a
    /// composed and a decomposed character as equal, while their bytes are
    /// different.
    ///
    /// - Parameters:
    ///   - walked: The paths of the folders that the walk gave, each folder
    ///     after the folder that holds it.
    ///   - files: The paths of the files that the list gave.
    ///   - isSameFolder: Tells if two paths are one folder on the disk, for
    ///     ``FilesGraphFolderNames/name(of:expecting:isSameFolder:)``.
    /// - Returns: The paths of the folders, in the order of the walk.
    static func namedAsListed(
        _ walked: [String], files: [String], isSameFolder: (String, String) -> Bool
    ) -> [String] {
        let listed = FilesGraphFolderNames(Set(files.flatMap(folders(holding:))).sorted())
        let names = walked.reduce(into: [String: String]()) { names, folder in
            let parent = folders(holding: folder).last
            let diskName = parent.map { folder.dropFirst($0.count) } ?? folder[...]
            let candidate = (parent.map { names[$0] ?? $0 } ?? "") + diskName
            names[folder] =
                listed.name(of: folder, expecting: candidate, isSameFolder: isSameFolder) ?? candidate
        }
        return walked.compactMap { folder in names[folder] }
    }

    /// Tells if two paths are one folder on the disk: the same file number on
    /// the same volume.
    ///
    /// - Parameters:
    ///   - first: The path of a folder, relative to the session folder.
    ///   - second: The path of the other folder, relative to the session
    ///     folder.
    ///   - root: The canonical session folder.
    /// - Returns: `true` for one folder. A path where there is nothing is not
    ///   the same folder as another path.
    static func isSameFolder(_ first: String, _ second: String, under root: URL) -> Bool {
        var firstStatus = stat()
        var secondStatus = stat()
        guard lstat(root.appendingPathComponent(first).path, &firstStatus) == 0,
            lstat(root.appendingPathComponent(second).path, &secondStatus) == 0
        else {
            return false
        }
        return firstStatus.st_dev == secondStatus.st_dev && firstStatus.st_ino == secondStatus.st_ino
    }

    /// Joins the two reads of the disk that make the tree: the list of the
    /// files, and the later walk of the folders.
    ///
    /// The disk can change between the two reads and during each one, so the
    /// reads can disagree on a path. Each path is in the result one time, and
    /// each item that holds another item is a folder:
    ///
    /// - A path that is a file in one read and a folder in the other is a
    ///   folder, because the walk of the folders is the later read.
    /// - A path that is a file, and that also holds a file of the same list,
    ///   is a folder.
    /// - A folder that became a file after the list of its files stays a
    ///   folder with these files. A folder that git ignores can hold a tracked
    ///   file, so the absence of a folder in the walk does not tell that it
    ///   went away.
    ///
    /// The change on the disk starts one more read, which gives the new state.
    ///
    /// - Parameters:
    ///   - leaves: The paths of the files and the packages.
    ///   - folders: The paths of the folders that the walk gave.
    /// - Returns: The leaves and the folders of the tree, with no path in the
    ///   two sets.
    static func joined(
        leaves: Set<String>, folders: Set<String>
    ) -> (leaves: Set<String>, folders: Set<String>) {
        let allFolders = folders.union(leaves.flatMap(Self.folders(holding:)))
        return (leaves.subtracting(allFolders), allFolders)
    }

    /// The folders that hold an item: each folder of its path, and not the
    /// session folder itself.
    ///
    /// - Parameter path: The path of the item, relative to the session folder.
    /// - Returns: The paths of the folders, the outer folder first.
    static func folders(holding path: String) -> [String] {
        let components = path.split(separator: "/")
        return components.indices.dropLast().map { last in
            components[...last].joined(separator: "/")
        }
    }

    /// The item of a file or a package, with its size and the time of its
    /// last change. A leaf whose attributes cannot be read has neither. A
    /// file that went away during the read gives no log record. Each other
    /// read failure goes to the log at the `error` level.
    ///
    /// - Parameters:
    ///   - path: The path of the leaf, relative to the session folder.
    ///   - kind: The kind of the leaf.
    ///   - root: The canonical session folder.
    /// - Returns: The item.
    static func item(at path: String, kind: FilesGraphKind, under root: URL) -> FilesGraphItem {
        let values = attributes(of: root.appendingPathComponent(path))
        return FilesGraphItem(
            path: path, kind: kind, size: kind == .file ? values?.fileSize : nil,
            modifiedAt: values?.contentModificationDate)
    }

    /// Tells if the error of a file read says that nothing is at the path.
    ///
    /// Foundation can report a POSIX cause inside a general Cocoa read error.
    /// For example, a path under a regular file gives `NSFileReadUnknownError`
    /// with `ENOTDIR` as its underlying error. Thus a Cocoa error that is not
    /// a "no such file" error gives the answer of its underlying error.
    ///
    /// - Parameter error: The error of the read.
    /// - Returns: `true` when no file is at the path, or when a folder of the
    ///   path is not a folder.
    static func isAbsentPathError(_ error: any Error) -> Bool {
        let nsError = error as NSError
        switch nsError.domain {
        case NSCocoaErrorDomain:
            if [NSFileReadNoSuchFileError, NSFileNoSuchFileError].contains(nsError.code) {
                return true
            }
            guard let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError else {
                return false
            }
            return isAbsentPathError(underlying)
        case NSPOSIXErrorDomain:
            return [ENOENT, ENOTDIR].map(Int.init).contains(nsError.code)
        default:
            return false
        }
    }

    /// The size and the time of the last change of a leaf.
    ///
    /// - Parameter url: The location of the leaf.
    /// - Returns: The attributes, or `nil` when they cannot be read. A read
    ///   failure other than an absent path goes to the log.
    private static func attributes(of url: URL) -> URLResourceValues? {
        do {
            return try url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        } catch {
            if !isAbsentPathError(error) {
                MultitoolTelemetry.logger.log(
                    .fileAttributesReadFailed, level: .error, metadata: MultitoolTelemetry.errorMetadata(of: error))
            }
            return nil
        }
    }
}

/// Finds the outer package that holds a file, and keeps the answer for each
/// folder that it examined, so one read of the tree examines each folder one
/// time.
struct PackageFinder {
    /// The canonical session folder.
    let root: URL

    /// The answer for each folder that the finder examined, by its path
    /// relative to the session folder.
    private var isPackageFolder: [String: Bool] = [:]

    /// Makes a finder for a session folder.
    ///
    /// - Parameter root: The canonical session folder.
    init(root: URL) {
        self.root = root
    }

    /// The leaf of the tree that holds a file: the outer package that holds
    /// it, or the file itself.
    ///
    /// - Parameter path: The path of the file, relative to the session folder.
    /// - Returns: The path of the leaf.
    mutating func leaf(of path: String) -> String {
        FilesGraphTree.folders(holding: path).first { folder in examine(folder) } ?? path
    }

    /// The outer package that holds a folder, or the folder itself when it is
    /// a package.
    ///
    /// - Parameter folder: The path of the folder, relative to the session
    ///   folder.
    /// - Returns: The path of the package, or `nil` for a folder that is not a
    ///   package and is in no package.
    mutating func package(at folder: String) -> String? {
        (FilesGraphTree.folders(holding: folder) + [folder]).first { candidate in examine(candidate) }
    }

    /// Tells if the finder found a package at a path.
    ///
    /// - Parameter path: The path, relative to the session folder.
    /// - Returns: `true` for a package.
    func isPackage(_ path: String) -> Bool {
        isPackageFolder[path] == true
    }

    /// Tells if a folder is a package, and keeps the answer.
    ///
    /// - Parameter folder: The path of the folder, relative to the session
    ///   folder.
    /// - Returns: `true` for a package.
    private mutating func examine(_ folder: String) -> Bool {
        if let known = isPackageFolder[folder] {
            return known
        }
        let url = root.appendingPathComponent(folder, isDirectory: true)
        let isPackage = Self.isPackage(url)
        isPackageFolder[folder] = isPackage
        return isPackage
    }

    /// Tells if the system shows a folder as one file.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: `true` for a package. A folder whose attributes cannot be
    ///   read is not a package, and the read failure goes to the log.
    static func isPackage(_ folder: URL) -> Bool {
        do {
            return try folder.resourceValues(forKeys: [.isPackageKey]).isPackage == true
        } catch {
            MultitoolTelemetry.logger.error(
                "The attributes of a folder cannot be read; the folder is not a package.",
                metadata: MultitoolTelemetry.errorMetadata(of: error))
            return false
        }
    }
}
