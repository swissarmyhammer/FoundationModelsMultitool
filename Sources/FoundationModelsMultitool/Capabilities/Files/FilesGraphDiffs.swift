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
    ///   read the status or a file of HEAD; `CancellationError` when the
    ///   task of the call is cancelled.
    func diffs() throws -> [FilesGraphDiff] {
        guard case .success(let location) = GitContext.locateRepository(containing: root) else {
            return []
        }
        // The list of the diffs tells of each file whether it changed.
        let (status, repository) = try Self.statusAndRepository(of: location, reachingWorkTree: true)
        let diffs = try status.allFiles.map { path throws(FilesGraphError) in
            try diff(of: path, renamedFrom: status.oldPathsOfRenamedFiles[exactly: path], in: location, of: repository)
        }
        return diffs.compactMap(\.self)
    }

    /// Reads the diff of one file of the status. It reaches only that file,
    /// and its path before a rename.
    ///
    /// - Parameter path: The path, relative to the session folder.
    /// - Returns: The diff, or `nil` when the file does not differ from HEAD
    ///   or the folder is in no repository.
    /// - Throws: ``FilesGraphError/gitFailed(reason:)`` when libgit2 cannot
    ///   read the repository, and `CancellationError`.
    func diff(ofChangedPath path: String) throws -> FilesGraphDiff? {
        guard case .success(let location) = GitContext.locateRepository(containing: root) else {
            return nil
        }
        // A file that did not change gives no diff, which depends on its content.
        ReadReach.note([absolutePath(of: path)])
        let (status, repository) = try Self.statusAndRepository(of: location, reachingWorkTree: false)
        // By the bytes: the note of the read above names the path of the caller.
        guard status.allFiles.containsBytes(of: path) else {
            return nil
        }
        return try diff(
            of: path, renamedFrom: status.oldPathsOfRenamedFiles[exactly: path], in: location, of: repository)
    }

    /// Reads the status of a repository, and opens it. The caller leaves out
    /// each diff of a denied path itself, with the path guard of the files
    /// capability.
    ///
    /// - Parameters:
    ///   - location: The repository.
    ///   - reachingWorkTree: Whether the result tells of each file of the work
    ///     tree whether it changed (`ReadReach`).
    /// - Returns: The status and the open repository.
    /// - Throws: ``FilesGraphError/gitFailed(reason:)`` and
    ///   `CancellationError`.
    private static func statusAndRepository(
        of location: GitRepositoryLocation, reachingWorkTree: Bool
    ) throws -> (GitStatus, LibGit2Repository) {
        try reading("the status of the repository") { () throws(LibGit2Error) in
            (
                try GitContext.readStatus(in: location, omitting: nil, reachingWorkTree: reachingWorkTree),
                try LibGit2Repository(discoveringFrom: location.workDirectory)
            )
        }
    }

    /// Reads the diff of one file of the status. The `git` endpoint reads
    /// the diff of each file of its status with it.
    ///
    /// - Parameters:
    ///   - path: The path of the file, relative to the session folder.
    ///   - oldPath: The path in HEAD before a staged rename, or `nil`.
    /// - Returns: The diff, or `nil` for a folder in no repository and when
    ///   neither HEAD nor the work tree holds the file.
    /// - Throws: ``FilesGraphError/gitFailed(reason:)`` when libgit2 cannot
    ///   open the repository or read the file in HEAD; `CancellationError`
    ///   when the task of the call is cancelled.
    func diff(ofPath path: String, renamedFrom oldPath: String?) throws -> FilesGraphDiff? {
        guard case .success(let location) = GitContext.locateRepository(containing: root) else {
            return nil
        }
        let repository = try Self.reading("the repository") { () throws(LibGit2Error) in
            try LibGit2Repository(discoveringFrom: location.workDirectory)
        }
        return try diff(of: path, renamedFrom: oldPath, in: location, of: repository)
    }

    /// Runs one read of libgit2, and gives its failure as the error of the
    /// endpoint.
    ///
    /// - Parameters:
    ///   - subject: What the read reads, with no absolute path.
    ///   - read: The read.
    /// - Returns: The value of the read.
    /// - Throws: ``FilesGraphError/gitFailed(reason:)`` when libgit2 cannot
    ///   make the read; `CancellationError` when the task of the call is
    ///   cancelled.
    private static func reading<Value>(
        _ subject: String, _ read: () throws(LibGit2Error) -> Value
    ) throws -> Value {
        do {
            return try read()
        } catch where error.isCancelled {
            throw CancellationError()
        } catch {
            throw failure(error, reading: subject)
        }
    }

    /// The error for a read that libgit2 could not do.
    ///
    /// The reason does not have the text of libgit2. libgit2 gives a finished
    /// text, which can have the absolute path of the session folder, of a
    /// repository above it, or of a git folder at another place. A client must
    /// not see where they are on the disk.
    ///
    /// - Parameters:
    ///   - error: The error of libgit2.
    ///   - subject: What libgit2 could not read, with no absolute path.
    /// - Returns: The error, with the subject and the code of libgit2.
    private static func failure(_ error: LibGit2Error, reading subject: String) -> FilesGraphError {
        .gitFailed(reason: "libgit2 cannot read \(subject) (libgit2 code \(error.code)).")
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
    /// - Throws: ``FilesGraphError/gitFailed(reason:)`` when libgit2 cannot read
    ///   the file in HEAD.
    private func diff(
        of path: String, renamedFrom oldPath: String?, in location: GitRepositoryLocation,
        of repository: LibGit2Repository
    ) throws(FilesGraphError) -> FilesGraphDiff? {
        let headPath = oldPath ?? path
        let before: FilesGraphDiffSide
        do {
            before = try headSide(of: headPath, in: location, of: repository)
        } catch {
            throw Self.failure(error, reading: "the file \(headPath) of HEAD")
        }
        let after = workTreeSide(of: path)
        guard let status = Self.status(before: before, after: after, isRenamed: oldPath != nil) else {
            return nil
        }
        let change = FileChange(
            kind: status.changeKind, path: absolutePath(of: headPath),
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
        // The read follows a link, so it reaches the target of the link too.
        ReadReach.note([url.path(percentEncoded: false)])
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
