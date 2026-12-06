// The diffs of the `files` GraphQL endpoint (MT-11): each file of the work
// tree of the session folder that differs from HEAD, with its unified diff.
//
// The status and the HEAD side come from libgit2 in the process, and no `git`
// process starts. The work-tree side is the file on the disk. The diff is the
// git-format section of `GitPatch`, the same text that the change events of
// the files verbs carry. A side that is not UTF-8 text gives the
// `Binary files ... differ` line of git. A work-tree file that cannot be read
// gives that line too, and the read failure goes to the log. A session folder
// in no repository has no diff.

import Foundation
import FoundationModelsExtras

/// The status of a file of the work tree against HEAD.
enum FilesGraphDiffStatus: String, Codable, CaseIterable, Sendable {
    /// A file that HEAD does not hold: new, untracked or staged.
    case added = "ADDED"

    /// A file that HEAD holds, with other content in the work tree.
    case modified = "MODIFIED"

    /// A file that HEAD holds and the work tree does not.
    case deleted = "DELETED"

    /// A file with a staged rename from another path of HEAD.
    case renamed = "RENAMED"

    /// The kind of the change that `GitPatch` renders for the status.
    var changeKind: FileChangeKind {
        switch self {
        case .added: .add
        case .modified: .modify
        case .deleted: .delete
        case .renamed: .move
        }
    }
}

/// The `FileDiff` object: one file of the work tree that differs from HEAD.
struct FilesGraphDiff: Codable, Sendable {
    /// The id of the diff: the path of the file.
    let id: ToolkitID

    /// The path of the file, relative to the session folder.
    let path: String

    /// The path of the file in HEAD before a rename, or `nil`.
    let oldPath: String?

    /// The status of the file against HEAD.
    let status: FilesGraphDiffStatus

    /// The unified diff of the file, from HEAD to the work tree.
    let diff: String
}

/// One side of a diff: the file in HEAD, or the file in the work tree.
enum FilesGraphDiffSide: Equatable {
    /// No file is at the path.
    case absent

    /// The file is UTF-8 text.
    case text(String)

    /// The file is not UTF-8 text.
    case binary

    /// The text of the side, or `nil` when it has none.
    var text: String? {
        switch self {
        case .text(let text): text
        case .absent, .binary: nil
        }
    }

    /// The side of a file with some bytes.
    ///
    /// - Parameters:
    ///   - data: The bytes of the file.
    ///   - isBinary: `true` when git sees the bytes as binary.
    /// - Returns: The text side, or the binary side.
    static func file(_ data: Data, isBinary: Bool = false) -> Self {
        guard !isBinary, let text = String(data: data, encoding: .utf8) else {
            return .binary
        }
        return .text(text)
    }
}

/// Reads the diffs of a session folder.
struct FilesGraphDiffReader {
    /// The canonical session folder.
    let root: URL

    /// Reads each file of the work tree that differs from HEAD.
    ///
    /// - Returns: The diffs, in path order, or none for a folder in no
    ///   repository.
    /// - Throws: ``FilesGraphError/gitFailed(reason:)`` when libgit2 cannot
    ///   read the status or a file of HEAD.
    func diffs() throws(FilesGraphError) -> [FilesGraphDiff] {
        let git = GitContext(root: root)
        guard case .success(let location) = git.repository else {
            return []
        }
        let status: GitStatus
        switch git.status() {
        case .success(let read):
            status = read
        case .failure(let rejection):
            throw .gitFailed(reason: rejection.correctiveMessage)
        }
        do {
            let repository = try LibGit2Repository(discoveringFrom: location.workDirectory)
            return try status.allFiles.compactMap { path in
                try diff(of: path, renamedFrom: status.oldPathsOfRenamedFiles[path], in: location, of: repository)
            }
        } catch {
            throw .gitFailed(reason: "\(error)")
        }
    }

    /// The diff of one file of the status.
    ///
    /// - Parameters:
    ///   - path: The path of the file, relative to the session folder.
    ///   - oldPath: The path in HEAD before a staged rename, or `nil`.
    ///   - location: The repository of the session folder.
    ///   - repository: The open repository.
    /// - Returns: The diff, or `nil` when neither HEAD nor the work tree holds
    ///   the file.
    /// - Throws: ``LibGit2Error`` when libgit2 cannot read the file in HEAD.
    private func diff(
        of path: String, renamedFrom oldPath: String?, in location: GitRepositoryLocation,
        of repository: LibGit2Repository
    ) throws(LibGit2Error) -> FilesGraphDiff? {
        let before = try headSide(of: oldPath ?? path, in: location, of: repository)
        let after = workTreeSide(of: path)
        guard let status = Self.status(before: before, after: after, isRenamed: oldPath != nil) else {
            return nil
        }
        let change = FileChange(
            kind: status.changeKind, path: absolutePath(of: oldPath ?? path),
            destinationPath: oldPath.map { _ in absolutePath(of: path) }, oldContent: before.text,
            newContent: after.text)
        return FilesGraphDiff(
            id: ToolkitID(path), path: path, oldPath: oldPath, status: status,
            diff: GitPatch.render([change], relativeTo: root))
    }

    /// The status of a file from its two sides.
    ///
    /// - Parameters:
    ///   - before: The side in HEAD.
    ///   - after: The side in the work tree.
    ///   - isRenamed: `true` for a staged rename.
    /// - Returns: The status, or `nil` when neither side holds the file.
    static func status(
        before: FilesGraphDiffSide, after: FilesGraphDiffSide, isRenamed: Bool
    ) -> FilesGraphDiffStatus? {
        switch (before, after) {
        case (.absent, .absent): nil
        case _ where isRenamed: .renamed
        case (.absent, _): .added
        case (_, .absent): .deleted
        default: .modified
        }
    }

    /// The side of a file in HEAD.
    ///
    /// - Parameters:
    ///   - path: The path of the file, relative to the session folder.
    ///   - location: The repository of the session folder.
    ///   - repository: The open repository.
    /// - Returns: The side. A repository with no commit holds no file.
    /// - Throws: ``LibGit2Error`` when libgit2 cannot read the file.
    private func headSide(
        of path: String, in location: GitRepositoryLocation, of repository: LibGit2Repository
    ) throws(LibGit2Error) -> FilesGraphDiffSide {
        guard let repositoryPath = location.repositoryPath(fromRootRelativePath: path) else {
            return .absent
        }
        switch try repository.blob(atPath: repositoryPath, revision: GitContext.defaultRef) {
        case .found(let blob):
            return .file(blob.content, isBinary: blob.isBinary)
        case .unknownRevision, .unknownPath, .notAFile:
            return .absent
        }
    }

    /// The side of a file in the work tree.
    ///
    /// - Parameter path: The path of the file, relative to the session folder.
    /// - Returns: The side. A file that cannot be read is binary, so the diff
    ///   shows that it differs and invents no text. The read failure goes to
    ///   the log at the `error` level.
    private func workTreeSide(of path: String) -> FilesGraphDiffSide {
        let url = root.appendingPathComponent(path, isDirectory: false)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .absent
        }
        do {
            return .file(try Data(contentsOf: url))
        } catch {
            MultitoolTelemetry.logger.log(
                .diffWorkTreeReadFailed, level: .error, metadata: MultitoolTelemetry.errorMetadata(of: error))
            return .binary
        }
    }

    /// The absolute path of a path relative to the session folder.
    ///
    /// - Parameter path: The relative path.
    /// - Returns: The absolute path.
    private func absolutePath(of path: String) -> String {
        root.appendingPathComponent(path, isDirectory: false).path
    }
}
