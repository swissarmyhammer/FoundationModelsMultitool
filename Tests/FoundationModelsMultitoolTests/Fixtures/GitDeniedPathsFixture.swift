// `GitDeniedPathsFixture` — a git repository with the denied paths of a host:
// one denied file beside its open neighbor, one denied folder, and one open
// file. Each file has two commits and a change in the work folder that is not
// committed. The suites of the denied paths of the git capability
// (`GitDeniedPathsTests`, `GitGraphDeniedPathsTests`) share it.
//
// The source request: ACPAgent keeps `secrets/addresses.json` in its local
// home, and a repository at the home (a dotfiles repository) holds that file.
// The git capability must not give its content.

import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// A repository that holds a denied file, a denied folder and open files.
struct GitDeniedPathsFixture {
    /// The denied file, relative to the work folder.
    static let deniedFile = DeniedPathsFixture.deniedFile

    /// The open file next to the denied file: its name starts with the name
    /// of the denied file.
    static let neighborFile = DeniedPathsFixture.neighborFile

    /// The folder that holds the denied file. The folder itself is open.
    static let secretsFolder = DeniedPathsFixture.secretsFolder

    /// The denied folder, relative to the work folder.
    static let deniedFolder = DeniedPathsFixture.deniedFolder

    /// A file in the denied folder.
    static let fileInDeniedFolder = DeniedPathsFixture.fileInDeniedFolder

    /// A folder in the denied folder. Git does not track it.
    static let folderInDeniedFolder = DeniedPathsFixture.folderInDeniedFolder

    /// An open file at the work folder.
    static let openFile = DeniedPathsFixture.openFile

    /// The text that each denied file holds, in each version. No open file
    /// and no path holds it, so a result that holds it shows a denied file.
    static let deniedMark = "hidden-value"

    /// The text that each open file holds, in each version.
    static let openMark = "plain-value"

    /// The versions of each file: the two commits, then the work folder.
    private static let versions = ["one", "two", "three"]

    /// The number of commits of the history.
    static let commitCount = 2

    /// The open path that a rename moves the denied file to.
    static let renamedFile = "moved.txt"

    /// The path in the denied folder that a rename moves an open file to.
    static let deniedRenameTarget = "\(deniedFolder)/moved.txt"

    /// The folder below the work folder that a root in a subfolder names.
    static let subfolder = "proj"

    /// The open files that each commit, and the work folder, change, in
    /// path order.
    static let openFiles = [openFile, neighborFile].sorted()

    /// The repository. It removes its folder when it goes.
    let repository: TemporaryGitRepository

    /// The denied paths of the host: the denied file and the denied folder,
    /// as absolute URLs.
    let deniedPaths: FilesDeniedPaths

    /// Makes the repository: two commits of each file, then a third version
    /// of each file in the work folder, not committed.
    ///
    /// - Throws: An error when a write or a commit fails.
    init() throws {
        repository = try TemporaryGitRepository()
        for (index, version) in Self.versions.enumerated() {
            for path in [Self.deniedFile, Self.fileInDeniedFolder] {
                try repository.write("\(Self.deniedMark) \(version)\n", to: path)
            }
            for path in [Self.neighborFile, Self.openFile] {
                try repository.write("\(Self.openMark) \(version)\n", to: path)
            }
            if index < Self.commitCount {
                try repository.commit(message: version)
            }
        }
        try FileManager.default.createDirectory(
            at: repository.workDirectory.appendingPathComponent(Self.folderInDeniedFolder, isDirectory: true),
            withIntermediateDirectories: true)
        deniedPaths = DeniedPathsFixture.deniedPaths(in: repository.workDirectory)
    }

    /// Moves the denied file to an open path and stages the rename. The file
    /// first gets its text of HEAD again, so git finds the rename.
    ///
    /// - Parameter newPath: The open path, relative to the work folder.
    /// - Throws: An error when the write, the move or the stage fails.
    func stageRenameOfDeniedFile(to newPath: String = renamedFile) throws {
        try stageRename(from: Self.deniedFile, to: newPath, mark: Self.deniedMark)
    }

    /// Moves the open file into the denied folder, at
    /// ``deniedRenameTarget``, and stages the rename. The file first gets
    /// its text of HEAD again, so git finds the rename.
    ///
    /// - Throws: An error when the write, the move or the stage fails.
    func stageRenameIntoDeniedFolder() throws {
        try stageRename(from: Self.openFile, to: Self.deniedRenameTarget, mark: Self.openMark)
    }

    /// Writes the text of HEAD to a file, then moves it and stages the
    /// rename.
    ///
    /// - Parameters:
    ///   - oldPath: The file, relative to the work folder.
    ///   - newPath: The new path, relative to the work folder.
    ///   - mark: The mark that the file holds.
    /// - Throws: An error when the write, the move or the stage fails.
    private func stageRename(from oldPath: String, to newPath: String, mark: String) throws {
        try repository.write("\(mark) \(Self.versions[Self.commitCount - 1])\n", to: oldPath)
        try repository.stageRename(from: oldPath, to: newPath)
    }

    /// A git context whose root is ``subfolder``: the denied file is outside
    /// the root.
    var subfolderContext: GitContext {
        GitContext(
            root: repository.workDirectory.appendingPathComponent(Self.subfolder, isDirectory: true),
            deniedPaths: deniedPaths)
    }

    /// The git context over the work folder, with the denied paths.
    var context: GitContext {
        GitContext(root: repository.workDirectory, deniedPaths: deniedPaths)
    }

    /// The `git` endpoint over the work folder, with the denied paths.
    var graph: GitGraph {
        GitGraph(root: repository.workDirectory, deniedPaths: deniedPaths)
    }

    /// The bytes of a file of the work folder.
    ///
    /// - Parameter path: The path of the file, relative to the work folder.
    /// - Returns: The bytes.
    /// - Throws: An error when the file cannot be read.
    func bytes(of path: String) throws -> Data {
        try Data(contentsOf: repository.workDirectory.appendingPathComponent(path, isDirectory: false))
    }

    /// The bytes of the index of the repository.
    ///
    /// - Returns: The bytes of `.git/index`.
    /// - Throws: An error when the index cannot be read.
    func indexBytes() throws -> Data {
        try bytes(of: ".git/index")
    }

    /// Makes a symbolic link in the work folder.
    ///
    /// - Parameters:
    ///   - name: The name of the link, relative to the work folder.
    ///   - target: The path that the link points at, relative to the work
    ///     folder.
    /// - Throws: An error when the link cannot be made.
    func link(_ name: String, to target: String) throws {
        try DeniedPathsFixture.link(name, to: target, in: repository.workDirectory)
    }

    /// Tells if a text shows the content of a denied file.
    ///
    /// - Parameter text: A text of a result.
    /// - Returns: `true` when the text holds ``deniedMark``.
    static func showsDeniedContent(_ text: String?) -> Bool {
        text?.contains(deniedMark) == true
    }

    /// Tells if a list of paths names a denied path.
    ///
    /// - Parameter paths: The paths of a result, relative to the work folder.
    /// - Returns: `true` when a path is the denied file or is in the denied
    ///   folder.
    static func namesDeniedPath(_ paths: [String]) -> Bool {
        paths.contains { path in path == deniedFile || path.hasPrefix(deniedFolder + "/") }
    }
}
