// `FilesGraphLevels` — the file tree of the `files` endpoint, read one folder
// at a time, for the walk that starts again at the cursor of a page
// (`FilesTreeWalk`).
//
// `FilesGraphTree.items(under:)` reads the whole tree: the list of the files
// of the repository, and the walk of each folder. This type gives the same
// items, one folder at a time. In a repository, the full read takes its files
// from libgit2: each file of the index, and each file of the work folder that
// the index does not hold and that the ignore rules do not exclude, in each
// folder that the status of libgit2 goes into. The status goes into a folder
// that the index holds paths in, and into a folder that the ignore rules do
// not exclude and that holds no `.git` entry. This type reads the same facts
// for one folder: the names on the disk, the names that the index holds in the
// folder, and the ignore rules for each other name. The walk of the folders
// goes into each folder that no rule excludes, and not below a folder with a
// `.git` entry. A folder of the walk is in the tree; each other folder is in
// the tree when it holds a file of the list.
//
// The full read can give a name that is not the name on the disk: the index
// can spell a folder with another letter case, and libgit2 gives the composed
// form of a decomposed name. This type does not make such names. When a folder
// that it reads has such a name, it throws `FilesGraphLevelsMismatch`, and the
// caller reads the page with the full read.

import Foundation

/// The error of a read of one level whose names the full read of the tree
/// can give with another spelling. The caller then reads the whole tree.
struct FilesGraphLevelsMismatch: Error {}

/// One item of the tree that ``FilesGraphLevels`` reads.
struct FilesGraphLevelItem {
    /// The path of the item, relative to the root of the levels.
    let path: String

    /// The kind of the item.
    let kind: FilesGraphKind

    /// Whether the walk of the folders of the full read gives the folder.
    /// `false` for a file and a package.
    let isWalked: Bool

    /// Whether the status of libgit2 goes into the folder, so its files are
    /// in the list of the files. `false` for a file and a package.
    let isEntered: Bool

    /// Whether the folder is in the tree only when it holds a file of the
    /// list: the walk of the folders does not give it.
    var needsAFile: Bool {
        kind != .file && !isWalked
    }
}

/// The file tree of a root, read one folder at a time.
struct FilesGraphLevels: FilesTreeLevels {
    /// The root of the levels: the root of the tree, or the work folder of
    /// another repository below it.
    let root: FilesGraphTreeRoot

    /// The repository of the root, or `nil` for a root that no work folder
    /// holds: then each file of a folder is in the list.
    private let git: FilesGraphLevelsGit?

    /// The key of an item, from its path relative to the root of the levels.
    private let keyOfPath: (String) -> String

    /// Opens the levels of a root: the repository that holds it, and its
    /// index.
    ///
    /// - Parameters:
    ///   - root: The root of the levels.
    ///   - keyOfPath: Gives the key of an item from its path.
    /// - Returns: The levels.
    /// - Throws: ``FilesGraphLevelsMismatch`` when the index of the
    ///   repository of the root cannot be read: the full read then uses its
    ///   own rule.
    static func open(_ root: FilesGraphTreeRoot, keyOfPath: @escaping (String) -> String) throws -> FilesGraphLevels {
        FilesGraphLevels(root: root, git: try FilesGraphLevelsGit.open(containing: root.url), keyOfPath: keyOfPath)
    }

    /// The key of an item: the path that a client sees.
    ///
    /// - Parameter item: The item.
    /// - Returns: The key.
    func key(of item: FilesGraphLevelItem) -> String {
        keyOfPath(item.path)
    }

    /// Tells if an item is a folder.
    ///
    /// - Parameter item: The item.
    /// - Returns: `true` for a folder; `false` for a file and a package.
    func isFolder(_ item: FilesGraphLevelItem) -> Bool {
        item.kind == .folder
    }

    /// The root of the levels as an item.
    ///
    /// The walk of the folders starts at the root. The status of libgit2
    /// goes into the root when it goes into each folder from the work folder
    /// to the root.
    ///
    /// - Returns: The item, with an empty path.
    /// - Throws: ``FilesGraphLevelsMismatch`` when the index spells a folder
    ///   above the root in another way.
    func rootItem() throws -> FilesGraphLevelItem {
        FilesGraphLevelItem(path: "", kind: .folder, isWalked: true, isEntered: try git?.entersRoot() ?? true)
    }

    /// Reads the items directly in a folder that can be in the tree. A
    /// folder that the walk of the folders does not give is in the tree only
    /// when it holds a file of the list: ``isInTree(_:)`` reads that.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: The items, in no fixed order.
    /// - Throws: ``FilesGraphLevelsMismatch`` when the full read can give a
    ///   name of the folder with another spelling, or when libgit2 cannot
    ///   read the ignore rules.
    func items(in folder: FilesGraphLevelItem) throws -> [FilesGraphLevelItem] {
        let level = try FilesGraphLevel.read(folder, of: root, git: git)
        return try level.names.compactMap { name in try item(named: name, in: level) }
    }

    /// Tells if an item that ``items(in:)`` gave is in the tree: a file, a
    /// folder of the walk of the folders, or a folder that holds a file of
    /// the list at some level below it. The read stops at the first such
    /// file.
    ///
    /// - Parameter item: The item.
    /// - Returns: `true` when the item is in the tree.
    /// - Throws: ``FilesGraphLevelsMismatch`` from a read below the item.
    func isInTree(_ item: FilesGraphLevelItem) throws -> Bool {
        guard item.needsAFile else {
            return true
        }
        let level = try FilesGraphLevel.read(item, of: root, git: git)
        return try level.names.contains { name in try self.item(named: name, in: level).map(isInTree) ?? false }
    }

    /// The item of one name of a folder, or `nil` when the name gives no item
    /// of the tree.
    ///
    /// - Parameters:
    ///   - name: The name on the disk.
    ///   - level: The folder.
    /// - Returns: The item.
    /// - Throws: ``FilesGraphLevelsMismatch`` from a read below the name.
    private func item(named name: String, in level: FilesGraphLevel) throws -> FilesGraphLevelItem? {
        let path = level.path(of: name)
        switch FilesGraphLevel.entryKind(at: level.url.appendingPathComponent(name)) {
        case .file:
            return try isListedFile(name, at: path, in: level)
                ? FilesGraphLevelItem(path: path, kind: .file, isWalked: false, isEntered: false) : nil
        case .folder:
            return try folderItem(named: name, at: path, in: level)
        case .other:
            return nil
        }
    }

    /// Tells if a regular file is in the list of the files.
    ///
    /// - Parameters:
    ///   - name: The name of the file.
    ///   - path: The path of the file, relative to the root.
    ///   - level: The folder of the file.
    /// - Returns: `true` for a file of the list that no host pattern excludes.
    /// - Throws: ``FilesGraphLevelsMismatch`` when libgit2 cannot read the
    ///   ignore rules.
    private func isListedFile(_ name: String, at path: String, in level: FilesGraphLevel) throws -> Bool {
        guard level.folder.isEntered, !root.excludes(file: path) else {
            return false
        }
        guard let git, !level.trackedFiles.contains(name) else {
            return true
        }
        return try !git.ignores(path, isFolder: false)
    }

    /// The item of a folder, or `nil` when the folder cannot be in the tree.
    ///
    /// - Parameters:
    ///   - name: The name of the folder.
    ///   - path: The path of the folder, relative to the root.
    ///   - level: The folder that holds it.
    /// - Returns: A folder, or a package, which is one leaf.
    /// - Throws: ``FilesGraphLevelsMismatch`` when libgit2 cannot read the
    ///   ignore rules.
    private func folderItem(named name: String, at path: String, in level: FilesGraphLevel) throws
        -> FilesGraphLevelItem?
    {
        guard !root.excludes(folder: path) else {
            return nil
        }
        let url = level.url.appendingPathComponent(name, isDirectory: true)
        let isIgnored = try git?.ignores(path, isFolder: true) ?? false
        let isWalked = level.folder.isWalked && !level.stopsTheWalk && !isIgnored
        let isEntered =
            git == nil || level.indexFolders.contains(name)
            || (level.folder.isEntered && !isIgnored && !FilesGraphLevel.holdsRepositoryEntry(url))
        guard isWalked || isEntered else {
            return nil
        }
        // A package is one leaf, as the Finder shows it.
        let kind: FilesGraphKind = PackageFinder.isPackage(url) ? .package : .folder
        return FilesGraphLevelItem(path: path, kind: kind, isWalked: isWalked, isEntered: isEntered)
    }
}

/// The repository of the root of ``FilesGraphLevels``.
struct FilesGraphLevelsGit {
    /// The open repository.
    private let repository: LibGit2Repository

    /// The path of the root relative to the work folder, empty for the work
    /// folder itself.
    private let prefix: String

    /// The index of the repository, sorted by the bytes of each path.
    private let index: LibGit2IndexNames

    /// Opens the repository that holds a root, and its index.
    ///
    /// - Parameter root: The canonical root.
    /// - Returns: The repository, or `nil` when no work folder holds the root.
    /// - Throws: ``FilesGraphLevelsMismatch`` when the index cannot be read.
    static func open(containing root: URL) throws -> FilesGraphLevelsGit? {
        guard let repository = FileWalker.openRepository(containing: root),
            let prefix = FileWalker.workFolderPrefix(of: root, in: repository)
        else {
            return nil
        }
        do {
            return FilesGraphLevelsGit(
                repository: repository, prefix: prefix, index: try LibGit2IndexNames.read(of: repository))
        } catch {
            throw FilesGraphLevelsMismatch()
        }
    }

    /// The path of an item relative to the work folder.
    ///
    /// - Parameter path: The path of the item, relative to the root.
    /// - Returns: The path, empty for the work folder.
    private func workPath(of path: String) -> String {
        FilesGraphLevel.joined(prefix, path)
    }

    /// The names that the index holds directly in a folder.
    ///
    /// - Parameter path: The path of the folder, relative to the root.
    /// - Returns: The names.
    /// - Throws: ``FilesGraphLevelsMismatch`` when a name is not UTF-8 text.
    func indexNames(in path: String) throws -> [LibGit2IndexName] {
        try indexNames(atWorkPath: workPath(of: path))
    }

    /// Tells if the ignore rules exclude a file or a folder.
    ///
    /// - Parameters:
    ///   - path: The path, relative to the root.
    ///   - isFolder: Whether the path names a folder.
    /// - Returns: `true` when the rules exclude it or a folder that holds it.
    /// - Throws: ``FilesGraphLevelsMismatch`` when libgit2 cannot read the
    ///   rules: the full read then uses its own rule.
    func ignores(_ path: String, isFolder: Bool) throws -> Bool {
        try ignores(atWorkPath: workPath(of: path), isFolder: isFolder)
    }

    /// Tells if the status of libgit2 goes into the root: into each folder
    /// from the work folder to the root.
    ///
    /// - Returns: `true` when the status goes into the root.
    /// - Throws: ``FilesGraphLevelsMismatch`` when the index spells a folder
    ///   above the root in another way, or when libgit2 cannot read the
    ///   ignore rules.
    func entersRoot() throws -> Bool {
        var isEntered = true
        var parent = ""
        for name in prefix.split(separator: "/").map(String.init) {
            let path = FilesGraphLevel.joined(parent, name)
            let names = try indexNames(atWorkPath: parent)
            try checkSpelling(of: name, at: path, among: names)
            let isIgnored = try ignores(atWorkPath: path, isFolder: true)
            isEntered = names.contains(LibGit2IndexName(name: name, isFolder: true)) || (isEntered && !isIgnored)
            parent = path
        }
        return isEntered
    }

    /// Checks that the index spells a folder above the root as the disk
    /// spells it.
    ///
    /// - Parameters:
    ///   - name: The name of the folder on the disk.
    ///   - path: The path of the folder, relative to the work folder.
    ///   - names: The names that the index holds in the folder above it.
    /// - Throws: ``FilesGraphLevelsMismatch`` when a name is not in the
    ///   composed form, or when the index holds the same folder with another
    ///   name.
    private func checkSpelling(of name: String, at path: String, among names: [LibGit2IndexName]) throws {
        let parent = FilesGraphTree.folders(holding: path).last ?? ""
        let isRespelled = names.contains { other in
            other.isFolder && other.name != name
                && repository.workDirectory.map { work in
                    FilesGraphTree.isSameFolder(FilesGraphLevel.joined(parent, other.name), path, under: work)
                } ?? false
        }
        guard ([name] + names.map(\.name)).allSatisfy(FilesGraphLevel.isComposed), !isRespelled else {
            throw FilesGraphLevelsMismatch()
        }
    }

    /// The names that the index holds directly in a folder.
    ///
    /// - Parameter path: The path of the folder, relative to the work folder.
    /// - Returns: The names.
    /// - Throws: ``FilesGraphLevelsMismatch`` when a name is not UTF-8 text.
    private func indexNames(atWorkPath path: String) throws -> [LibGit2IndexName] {
        guard let names = index.names(in: path) else {
            throw FilesGraphLevelsMismatch()
        }
        return names
    }

    /// Tells if the ignore rules exclude a file or a folder.
    ///
    /// - Parameters:
    ///   - path: The path, relative to the work folder.
    ///   - isFolder: Whether the path names a folder.
    /// - Returns: `true` when the rules exclude it or a folder that holds it.
    /// - Throws: ``FilesGraphLevelsMismatch`` when libgit2 cannot read the
    ///   rules.
    private func ignores(atWorkPath path: String, isFolder: Bool) throws -> Bool {
        do {
            return isFolder ? try repository.ignores(folder: path) : try repository.ignores(file: path)
        } catch {
            throw FilesGraphLevelsMismatch()
        }
    }
}

/// The facts of one folder that ``FilesGraphLevels`` reads.
struct FilesGraphLevel {
    /// The kind of an entry of a folder on the disk.
    enum EntryKind {
        /// A regular file.
        case file

        /// A folder.
        case folder

        /// A symbolic link, or another kind of entry, which is not an item
        /// of the tree.
        case other
    }

    /// The entry that makes a folder the work folder of a repository.
    private static let repositoryEntry = ".git"

    /// The folder.
    let folder: FilesGraphLevelItem

    /// The location of the folder.
    let url: URL

    /// The names of the folder on the disk that are not hidden.
    let names: [String]

    /// The names of the files that the index holds directly in the folder.
    let trackedFiles: Set<String>

    /// The names of the folders that the index holds paths in.
    let indexFolders: Set<String>

    /// Whether the walk of the folders stops at the folder: a folder below
    /// the root, in a repository, with a `.git` entry.
    let stopsTheWalk: Bool

    /// Reads the facts of a folder.
    ///
    /// - Parameters:
    ///   - folder: The folder.
    ///   - root: The root of the levels.
    ///   - git: The repository of the root, or `nil`.
    /// - Returns: The facts.
    /// - Throws: ``FilesGraphLevelsMismatch`` when a name of the disk or of
    ///   the index is not in the composed form, or when the index has a name
    ///   that the disk finds with another spelling.
    static func read(
        _ folder: FilesGraphLevelItem, of root: FilesGraphTreeRoot, git: FilesGraphLevelsGit?
    ) throws -> FilesGraphLevel {
        let url = root.url.appendingPathComponent(folder.path, isDirectory: true)
        // A folder that cannot be read holds no item, the same as in the full
        // read: libgit2 and the walk of the folders skip it.
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).filter { name in
            !FileWalker.isHidden(name)
        }
        let indexNames = try git?.indexNames(in: folder.path).filter { !FileWalker.isHidden($0.name) } ?? []
        let level = FilesGraphLevel(
            folder: folder, url: url, names: names, trackedFiles: Set(indexNames.filter { !$0.isFolder }.map(\.name)),
            indexFolders: Set(indexNames.filter(\.isFolder).map(\.name)),
            stopsTheWalk: git != nil && !folder.path.isEmpty && holdsRepositoryEntry(url))
        try level.checkSpelling(of: indexNames.map(\.name))
        return level
    }

    /// Checks that the full read gives each name of the folder as the disk
    /// gives it.
    ///
    /// - Parameter indexNames: The names that the index holds in the folder.
    /// - Throws: ``FilesGraphLevelsMismatch`` when a name is not in the
    ///   composed form, or when the index has a name that is not a name on
    ///   the disk while the disk finds it: another spelling of a name.
    private func checkSpelling(of indexNames: [String]) throws {
        let diskNames = Set(names)
        guard (names + indexNames).allSatisfy(Self.isComposed),
            !indexNames.contains(where: { name in
                !diskNames.contains(name) && Self.entryExists(url.appendingPathComponent(name))
            })
        else {
            throw FilesGraphLevelsMismatch()
        }
    }

    /// The path of a name of the folder, relative to the root.
    ///
    /// - Parameter name: The name.
    /// - Returns: The path.
    func path(of name: String) -> String {
        Self.joined(folder.path, name)
    }

    /// Joins a folder and a name.
    ///
    /// - Parameters:
    ///   - folder: The path of the folder, empty for the root.
    ///   - name: The name.
    /// - Returns: The path.
    static func joined(_ folder: String, _ name: String) -> String {
        folder.isEmpty ? name : name.isEmpty ? folder : folder + "/" + name
    }

    /// Tells if a text is in the composed form (NFC). Two texts in that form
    /// are equal for Swift only when their bytes are equal.
    ///
    /// - Parameter text: The text.
    /// - Returns: `true` for the composed form.
    static func isComposed(_ text: String) -> Bool {
        text.precomposedStringWithCanonicalMapping.utf8.elementsEqual(text.utf8)
    }

    /// The kind of an entry, which does not follow a symbolic link.
    ///
    /// - Parameter url: The entry.
    /// - Returns: The kind; `.other` for an entry that cannot be read.
    static func entryKind(at url: URL) -> EntryKind {
        var status = stat()
        guard lstat(url.path, &status) == 0 else {
            return .other
        }
        switch status.st_mode & S_IFMT {
        case S_IFREG: return .file
        case S_IFDIR: return .folder
        default: return .other
        }
    }

    /// Tells if an entry exists, also a symbolic link that points at nothing.
    ///
    /// - Parameter url: The entry.
    /// - Returns: `true` when the entry exists.
    private static func entryExists(_ url: URL) -> Bool {
        var status = stat()
        return lstat(url.path, &status) == 0
    }

    /// Tells if a folder has a `.git` entry, as the walk of the folders and
    /// the status of libgit2 test it.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: `true` when the folder has the entry.
    static func holdsRepositoryEntry(_ folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(repositoryEntry).path)
    }
}
