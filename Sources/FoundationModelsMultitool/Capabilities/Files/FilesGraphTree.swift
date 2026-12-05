// The file tree of the `files` GraphQL endpoint (MT-11): each file, folder
// and package of a session folder, with what a change of the item changes.
//
// The tree is the walk of `FolderFiles`: in a repository libgit2 reads the
// tracked files and the untracked files that the ignore rules do not exclude,
// in the process, and outside a repository a plain walk is used. The walk
// gives no hidden path, no symbolic link and no `.git` file. The tree then
// drops each file that a host exclude pattern names, so a client sees no file
// that the search verbs of the model skip. A package (for example an `.rtfd`
// document or an `.app` bundle) is one leaf, as the Finder shows it, and the
// tree has each folder that holds a leaf.

import Foundation

/// The kind of an item of the file tree.
enum FilesGraphKind: String, Codable, CaseIterable, Sendable {
    /// A regular file.
    case file = "FILE"

    /// A folder that holds at least one item of the tree.
    case folder = "FOLDER"

    /// A folder that the system shows as one file, for example an `.rtfd`
    /// document. The tree holds none of its files.
    case package = "PACKAGE"
}

/// One item of the file tree, and what a change of the item changes.
struct FilesGraphItem: Equatable, Sendable {
    /// The path of the item, relative to the session folder.
    let path: String

    /// The kind of the item.
    let kind: FilesGraphKind

    /// The size of a file in bytes, or `nil` for a folder and a package.
    let size: Int?

    /// The time of the last change of the content of a file or a package, or
    /// `nil` for a folder.
    let modifiedAt: Date?
}

/// Reads the file tree of a session folder.
enum FilesGraphTree {
    /// Reads the items of the tree under a session folder.
    ///
    /// - Parameters:
    ///   - root: The session folder.
    ///   - excludePatterns: The host exclude patterns of the files capability.
    /// - Returns: Each item, in path order. A folder that does not exist gives
    ///   no item.
    static func items(under root: URL, excluding excludePatterns: ExcludePatterns) async -> [FilesGraphItem] {
        let canonicalRoot = FileWalker.canonicalDirectory(root)
        let files = await FolderFiles.list(in: canonicalRoot).filter { path in
            !excludePatterns.excludes(relativePath: path)
        }
        var packages = PackageFinder(root: canonicalRoot)
        let leaves = Set(files.map { path in packages.leaf(of: path) })
        let folders = Set(leaves.flatMap(Self.folders(holding:)))
        let leafItems = leaves.map { path in
            item(at: path, kind: packages.isPackage(path) ? .package : .file, under: canonicalRoot)
        }
        let folderItems = folders.map { path in
            FilesGraphItem(path: path, kind: .folder, size: nil, modifiedAt: nil)
        }
        return (leafItems + folderItems).sorted { $0.path < $1.path }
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
    /// last change. A file that went away during the read has neither.
    ///
    /// - Parameters:
    ///   - path: The path of the leaf, relative to the session folder.
    ///   - kind: The kind of the leaf.
    ///   - root: The canonical session folder.
    /// - Returns: The item.
    private static func item(at path: String, kind: FilesGraphKind, under root: URL) -> FilesGraphItem {
        let url = root.appendingPathComponent(path)
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return FilesGraphItem(
            path: path, kind: kind, size: kind == .file ? values?.fileSize : nil,
            modifiedAt: values?.contentModificationDate)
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
