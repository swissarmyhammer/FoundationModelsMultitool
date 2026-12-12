// `AtomicWriter` — atomic file writes plus the encoding and line-ending
// conventions the file verbs preserve.
//
// A behavioral port of `../FoundationModelsFileTool/Sources/FileTool/
// AtomicWriter.swift`. The sibling declares the type `public` for its own
// module surface; this package keeps it internal, the same way `FileLines`,
// `PathGuard`, and `PathCorrective` beside it do.
//
// eventplan.md § "Consolidation of the siblings": the Files capability gets
// `AtomicWriter`, and capabilities keep their own serialization where order
// is important (atomic file writes). The write verb (task ^p238zzp) and the
// edit verb (task ^v5xap97, which commits `EditEngine`'s content) consume
// this primitive; until they land, the ported suite (`AtomicWriterTests`)
// is the one caller.

import Darwin
import Foundation

/// Writes file bytes atomically and owns the encoding and line-ending conventions the write and edit operations preserve.
///
/// The write path never mutates the target in place. It writes the new bytes
/// to a sibling temporary file — `{path}.tmp.{UUID}` in the *same directory*
/// as the target, thus the final ``Foundation/FileManager``-free `rename`
/// stays on one filesystem and is therefore atomic — and only then renames
/// the temporary file onto the target, which atomically replaces any existing
/// file. A single cleanup path removes the temporary file on *any* failure (a
/// failed write, a failed permission re-application, or a failed rename),
/// thus an interrupted write can never leave a partial file or a stray
/// temporary behind. When the target already exists, its permission bits are
/// re-applied to the replacement, thus overwriting, for example, a `0755`
/// script keeps it executable.
///
/// The type also owns the text conventions the operations must preserve
/// across a rewrite: byte-order-mark-aware ``TextEncoding`` detection with a
/// UTF-8 fallback (``decode(_:)``), symmetric re-encoding (``encode(_:as:)``),
/// and ``LineEnding`` detection (``detectLineEnding(in:)``). The `write file`
/// operation writes freshly supplied UTF-8 content, thus it uses only the
/// write path; the `edit file` operation reads an existing file, detects its
/// encoding and line ending, and re-encodes the edited text with the same
/// convention, thus it consumes the detection and re-encode hooks as well.
enum AtomicWriter {
    // MARK: Temporary-file naming

    /// The infix between the target path and the unique suffix of a temporary file name.
    ///
    /// A temporary file is named `{target path}\(temporaryFileInfix){UUID}`,
    /// thus it sits in the same directory as the target and a directory scan
    /// can recognize a leftover by this infix.
    private static let temporaryFileInfix = ".tmp."

    // MARK: Write path

    /// What a write does when something is at its destination.
    enum ExistingFileRule: Sendable {
        /// The write replaces the file that is there.
        case replaced
        /// The write leaves the file that is there, and throws
        /// ``DestinationExistsError``. The file system decides in the same
        /// step that makes the file, so no other writer can make a file
        /// between the check and the write.
        case refused
    }

    /// Something is at the destination of a write whose rule is
    /// ``ExistingFileRule/refused``.
    struct DestinationExistsError: Error {
        /// The temporary file of the write when it cannot be removed, else nothing.
        var leftFiles: [LeftFile] = []
    }

    /// A write prepared on disk but not yet committed onto its destination.
    ///
    /// ``AtomicWriter/stage(_:to:)`` returns one of these after writing the
    /// new bytes to a sibling temporary file (permission bits already applied)
    /// but *before* renaming it onto the destination. This splits the
    /// single-shot ``AtomicWriter/write(_:to:)`` into two phases, thus a
    /// multi-file patch can stage every file first and only then ``commit()``
    /// them, shrinking the partial-write window to the sequence of renames. On
    /// any staging failure or an abandoned patch, ``discard()`` removes the
    /// temporary file, leaving the destination untouched.
    struct StagedWrite {
        /// The sibling temporary file holding the staged bytes.
        let temporaryURL: URL

        /// The destination the staged bytes commit onto.
        let destinationURL: URL

        /// The destination's permission bits when it already existed, else `nil`.
        ///
        /// Captured at stage time and already applied to ``temporaryURL``,
        /// thus the commit is a pure rename; retained for inspection and thus
        /// the staging contract is visible on the value.
        let permissionBits: mode_t?

        /// Rename the staged temporary file onto its destination, atomically.
        ///
        /// The commit phase of a staged write: a single rename that, by
        /// default, atomically replaces any existing destination on one
        /// filesystem. The caller removes the temporary file via
        /// ``discard()`` if a commit in a multi-file sequence fails.
        ///
        /// - Parameter existingFile: what to do when something is at the
        ///   destination; ``ExistingFileRule/replaced`` (the default)
        ///   replaces it.
        /// - Parameter steps: the file system calls of the rename.
        /// - Returns: the identity of the file that is now at the destination,
        ///   or `nil` when it cannot be read.
        /// - Throws: a ``DestinationExistsError`` when something is at the
        ///   destination and the rule refuses it, or an ``AtomicWriteError``
        ///   when the rename fails for another cause.
        @discardableResult
        func commit(
            existingFile: ExistingFileRule = .replaced, steps: RenameSteps = .system
        ) throws -> FileIdentity? {
            try AtomicWriter.rename(temporaryURL, onto: destinationURL, existingFile: existingFile, steps: steps)
        }

        /// Remove the staged temporary file, leaving the destination untouched.
        ///
        /// Idempotent and non-throwing: a `discard()` after a successful
        /// ``commit()`` (the temporary file is gone, renamed onto the
        /// destination) or a second `discard()` is a no-op, thus it is safe
        /// to call on every staged write when rolling back an abandoned
        /// patch.
        ///
        /// - Returns: the temporary file when it cannot be removed, else nothing.
        @discardableResult
        func discard() -> [LeftFile] {
            AtomicWriter.removeTemporaryFile(.newFile(at: temporaryURL))
        }
    }

    /// Stage `data` for `url`: write it to a sibling temp without committing.
    ///
    /// The preparation phase of an atomic write. Creates the target's parent
    /// directories if they do not exist, writes the bytes to a sibling
    /// temporary file in the destination's own directory, and re-applies the
    /// destination's existing permission bits when overwriting — but does
    /// *not* rename onto the destination, thus the destination is untouched
    /// until ``StagedWrite/commit()``. On any failure the temporary file is
    /// removed and the error is rethrown. If the temporary file cannot be
    /// removed, ``AtomicWriteError/leftFiles`` names it.
    ///
    /// - Parameters:
    ///   - data: the bytes to stage.
    ///   - url: the destination file URL.
    /// - Returns: a ``StagedWrite`` ready to commit or discard.
    /// - Throws: the underlying error when creating a directory or writing the
    ///   bytes fails, or an ``AtomicWriteError`` when re-applying permissions fails.
    static func stage(_ data: Data, to url: URL) throws -> StagedWrite {
        let originalPermissions = existingPermissionBits(of: url)
        try createParentDirectory(of: url)
        let temporaryURL = makeTemporaryURL(for: url)
        do {
            try data.write(to: temporaryURL)
            if let originalPermissions {
                try applyPermissionBits(originalPermissions, to: temporaryURL)
            }
        } catch {
            throw failure(error, leaving: removeTemporaryFile(.newFile(at: temporaryURL)))
        }
        return StagedWrite(temporaryURL: temporaryURL, destinationURL: url, permissionBits: originalPermissions)
    }

    /// Write `data` to `url` atomically, creating parents and preserving permissions.
    ///
    /// A single-shot ``stage(_:to:)`` immediately followed by
    /// ``StagedWrite/commit()``, thus one temp+rename implementation serves
    /// both the single-file write and the multi-file staged commit. Creates
    /// the target's parent directories if they do not exist, writes the bytes
    /// to a sibling temporary file, re-applies the original file's permission
    /// bits when overwriting, and renames the temporary file onto the target.
    /// On any failure the temporary file is removed and the error is
    /// rethrown, leaving the target untouched. If the temporary file cannot be
    /// removed, the `leftFiles` of the error name it.
    ///
    /// - Parameters:
    ///   - data: the bytes to write.
    ///   - url: the destination file URL.
    ///   - existingFile: what to do when something is at the destination;
    ///     ``ExistingFileRule/replaced`` (the default) replaces it.
    ///   - steps: the file system calls of the rename.
    /// - Throws: a ``DestinationExistsError`` when something is at the
    ///   destination and the rule refuses it, an ``AtomicWriteError`` when the
    ///   rename fails for another cause, or the underlying error when creating
    ///   a directory or writing the bytes fails.
    static func write(
        _ data: Data, to url: URL, existingFile: ExistingFileRule = .replaced, steps: RenameSteps = .system
    ) throws {
        let staged = try stage(data, to: url)
        do {
            try staged.commit(existingFile: existingFile, steps: steps)
        } catch {
            throw failure(error, leaving: staged.discard())
        }
    }

    /// The error of a call that failed, with the files that the call leaves.
    ///
    /// - Parameters:
    ///   - error: the error of the call.
    ///   - files: the files that the call leaves.
    /// - Returns: `error` when the call leaves no file. Else a
    ///   ``DestinationExistsError`` for an error of that type, because the
    ///   caller reads the type, or an ``AtomicWriteError``. The two also name
    ///   the files.
    private static func failure(_ error: any Error, leaving files: [LeftFile]) -> any Error {
        if files.isEmpty { return error }
        if error is DestinationExistsError { return DestinationExistsError(leftFiles: error.leftFiles + files) }
        return AtomicWriteError(error, leaving: files)
    }

    /// The sibling temporary-file URL for a target, in the target's own directory.
    ///
    /// - Parameter url: the destination file URL.
    /// - Returns: a `{path}\(temporaryFileInfix){UUID}` URL in the same directory.
    private static func makeTemporaryURL(for url: URL) -> URL {
        URL(fileURLWithPath: url.path + temporaryFileInfix + UUID().uuidString)
    }

    /// A hidden temporary-file URL in the folder of a file. The name does not
    /// hold the name of the file, thus a long file name cannot make it too long.
    ///
    /// - Parameter url: the file URL.
    /// - Returns: a `\(temporaryFileInfix){UUID}` URL in the same directory.
    static func hiddenTemporaryURL(beside url: URL) -> URL {
        url.deletingLastPathComponent()
            .appendingPathComponent(temporaryFileInfix + UUID().uuidString, isDirectory: false)
    }

    /// Remove a temporary file of this package.
    ///
    /// The name of a temporary file has a new UUID, thus no other writer has a
    /// file at that path. A failure goes to the log and to the caller. The
    /// record does not hold the path, because the path is content of the user.
    ///
    /// - Parameter file: the temporary file; a path with no file is not a failure.
    /// - Returns: the file when it cannot be removed, else nothing.
    static func removeTemporaryFile(_ file: LeftFile) -> [LeftFile] {
        do {
            try unlinkFile(at: file.url, allowsMissingFile: true)
            return []
        } catch {
            // A disk operation that fails is an expected condition, thus it is
            // a result for the caller and no `assertionFailure`.
            MultitoolTelemetry.logger.log(
                .temporaryFileRemovalFailed, level: .error, metadata: MultitoolTelemetry.errorMetadata(of: error))
            return [file]
        }
    }

    /// Create the target's parent directory, including any missing intermediate directories.
    ///
    /// A no-op when the parent already exists. Extracted, thus the write path
    /// reads as a single sequence of steps.
    ///
    /// - Parameter url: the destination file URL whose parent to create.
    /// - Throws: the underlying error when the directory cannot be created.
    private static func createParentDirectory(of url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
    }

    // MARK: Renames

    /// The file system calls of a rename, as values. A test gives the calls of
    /// a filesystem that this Mac does not have.
    struct RenameSteps: Sendable {
        /// Calls `renamex_np` with a source, a destination and flags. Gives the
        /// `errno` of a failure, or `nil`.
        var rename: @Sendable (_ source: URL, _ destination: URL, _ flags: UInt32) -> Int32?

        /// Copies the bytes and the properties of the first open file into the
        /// second one. Gives the `errno` of a failure, or `nil`.
        var copy: @Sendable (_ source: Int32, _ destination: Int32) -> Int32?

        /// Sets the flags of the file at a path. Gives the `errno` of a failure,
        /// or `nil`.
        var changeFlags: @Sendable (_ file: URL, _ flags: UInt32) -> Int32?

        /// The calls of the system.
        static let system = RenameSteps(
            rename: { source, destination, flags in
                renamex_np(source.path, destination.path, flags) == 0 ? nil : errno
            },
            copy: { source, destination in
                fcopyfile(source, destination, nil, copyfile_flags_t(COPYFILE_ALL)) == 0 ? nil : errno
            },
            changeFlags: { file, flags in
                chflags(file.path, flags) == 0 ? nil : errno
            })
    }

    /// The identity of one file on the disk, which tells the file that a call
    /// made from a file that another writer put at the same path.
    struct FileIdentity: Equatable, Sendable {
        /// The device of the file.
        private let device: dev_t

        /// The number of the file on its device.
        private let inode: ino_t

        /// Reads the identity from the status of a file.
        ///
        /// - Parameter status: the status.
        fileprivate init(_ status: stat) {
            device = status.st_dev
            inode = status.st_ino
        }

        /// Reads the identity of the file at a path, and does not follow a symlink.
        ///
        /// - Parameter url: the path.
        fileprivate init?(at url: URL) {
            var status = stat()
            guard lstat(url.path, &status) == 0 else { return nil }
            self.init(status)
        }

        /// Reads the identity of an open file.
        ///
        /// On exFAT, the inode number of an empty file changes with its first
        /// bytes. Thus call this only after the last write to the file.
        ///
        /// - Parameter descriptor: the descriptor of the file.
        fileprivate init?(of descriptor: Int32) {
            var status = stat()
            guard fstat(descriptor, &status) == 0 else { return nil }
            self.init(status)
        }
    }

    /// What is at a path where a call put its own file.
    enum Occupant {
        /// Nothing is there.
        case nothing
        /// The file of the call is there.
        case ownFile
        /// The file of another writer is there.
        case otherFile
        /// The file system does not tell.
        case unknown
    }

    /// What is at a path where a call put its own file.
    ///
    /// - Parameters:
    ///   - url: the path.
    ///   - identity: the identity of the file of the call, or `nil` when it is
    ///     not known.
    /// - Returns: what is there.
    static func occupant(of url: URL, expecting identity: FileIdentity?) -> Occupant {
        var status = stat()
        guard lstat(url.path, &status) == 0 else {
            return errno == ENOENT ? .nothing : .unknown
        }
        guard let identity else { return .unknown }
        return FileIdentity(status) == identity ? .ownFile : .otherFile
    }

    /// A file that a call leaves at a path where the caller does not expect it.
    enum LeftFile: Equatable, Sendable {
        /// The file that was at a path is at another path now.
        case original(of: URL, at: URL)

        /// A new file that the call made stays.
        case newFile(at: URL)

        /// The path where the file is.
        var url: URL {
            switch self {
            case .original(_, let url), .newFile(let url): url
            }
        }

        /// The sentence that tells where the file is.
        ///
        /// - Parameter shownPath: gives the path of a location that the reader sees.
        /// - Returns: the sentence.
        func message(shownPath: (URL) -> String) -> String {
            switch self {
            case .original(let original, let url): "The original of \(shownPath(original)) is at \(shownPath(url))."
            case .newFile(let url): "A new file that can be incomplete stays at \(shownPath(url))."
            }
        }
    }

    /// Rename `source` onto `destination`.
    ///
    /// Uses `renamex_np`, thus the step is atomic on a single filesystem. With
    /// ``ExistingFileRule/replaced`` it is the POSIX `rename`, which replaces
    /// any existing file. With ``ExistingFileRule/refused`` the file system
    /// refuses a destination that exists. A filesystem that has no exclusive
    /// rename (exFAT and FAT give `ENOTSUP`) gets
    /// ``moveWithExclusiveCreate(_:to:steps:)``, which refuses such a
    /// destination too.
    ///
    /// - Parameters:
    ///   - source: the file to rename.
    ///   - destination: the target.
    ///   - existingFile: what to do when something is at the target.
    ///   - steps: the file system calls.
    /// - Returns: the identity of the file that is now at the target, or `nil`
    ///   when it cannot be read.
    /// - Throws: a ``DestinationExistsError`` when something is at the target
    ///   and the rule refuses it, or an ``AtomicWriteError`` carrying the
    ///   `errno` description when the rename fails for another cause (for
    ///   example, when a replaced `destination` is an existing directory).
    @discardableResult
    static func rename(
        _ source: URL, onto destination: URL, existingFile: ExistingFileRule, steps: RenameSteps = .system
    ) throws -> FileIdentity? {
        let identity = FileIdentity(at: source)
        guard let code = steps.rename(source, destination, existingFile.renameFlags) else { return identity }
        guard existingFile == .refused, code == ENOTSUP else {
            throw renameError(code: code, existingFile: existingFile, destination: destination)
        }
        return try moveWithExclusiveCreate(source, to: destination, steps: steps)
    }

    /// Move `source` to a free `destination` on a filesystem that has no
    /// exclusive rename.
    ///
    /// Makes the destination with an exclusive `open`, copies the bytes and the
    /// properties of the source into it, then removes the source. It never
    /// replaces a file. The move is not atomic: until it ends, a reader can see
    /// a part of the bytes at the destination.
    ///
    /// - Parameters:
    ///   - source: the file to move, which is a temporary file of this package.
    ///     No other writer uses its path.
    ///   - destination: the target, where nothing must be.
    ///   - steps: the file system calls.
    /// - Returns: the identity of the new file, or `nil` when it cannot be read.
    /// - Throws: a ``DestinationExistsError`` when something is at the target,
    ///   or an ``AtomicWriteError`` for another failure. After a failure, the
    ///   source is there, and the file that this call made is not. If that file
    ///   cannot be removed, ``AtomicWriteError/leftFiles`` names it.
    private static func moveWithExclusiveCreate(
        _ source: URL, to destination: URL, steps: RenameSteps
    ) throws -> FileIdentity? {
        let input = open(source.path, O_RDONLY | O_CLOEXEC)
        guard input >= 0 else {
            throw renameError(code: errno, existingFile: .refused, destination: destination)
        }
        defer { close(input) }
        let output = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, newFilePermissionBits)
        guard output >= 0 else {
            throw renameError(code: errno, existingFile: .refused, destination: destination)
        }
        let copyCode = steps.copy(input, output)
        let identity = FileIdentity(of: output)
        let closeCode = close(output) == 0 ? nil : errno
        do {
            if let code = copyCode ?? closeCode {
                throw AtomicWriteError(couldNot: .replace, destination, code: code)
            }
            try unlinkFile(at: source)
            return identity
        } catch {
            throw failure(error, leaving: removeNewFile(at: destination, identity: identity, steps: steps))
        }
    }

    /// Remove the new file of a move that failed, and never the file of another
    /// writer.
    ///
    /// - Parameters:
    ///   - url: the path of the new file.
    ///   - identity: the identity of the new file, or `nil` when it is not known.
    ///   - steps: the file system calls.
    /// - Returns: the new file when it stays, else nothing.
    private static func removeNewFile(at url: URL, identity: FileIdentity?, steps: RenameSteps) -> [LeftFile] {
        switch occupant(of: url, expecting: identity) {
        case .nothing, .otherFile:
            return []
        case .unknown:
            return [.newFile(at: url)]
        case .ownFile:
            // The copy can give the file a flag that refuses its removal.
            var status = stat()
            guard lstat(url.path, &status) == 0 else { return [.newFile(at: url)] }
            let flags = status.st_flags & ~removalBlockingFlags
            if flags != status.st_flags, steps.changeFlags(url, flags) != nil { return [.newFile(at: url)] }
            return removeTemporaryFile(.newFile(at: url))
        }
    }

    /// The flags of the owner that refuse the removal of a file.
    private static let removalBlockingFlags = UInt32(UF_IMMUTABLE | UF_APPEND)

    /// The permission bits of the new file of
    /// ``moveWithExclusiveCreate(_:to:steps:)`` until it has those of the
    /// source: only the owner can use it.
    private static let newFilePermissionBits: mode_t = 0o600

    /// The error of a rename or of an exclusive `open` that failed.
    ///
    /// - Parameters:
    ///   - code: the `errno` of the failure.
    ///   - existingFile: the rule of the call.
    ///   - destination: the target of the call.
    /// - Returns: a ``DestinationExistsError`` when the rule refused something
    ///   at the target, or an ``AtomicWriteError``.
    private static func renameError(
        code: Int32, existingFile: ExistingFileRule, destination: URL
    ) -> any Error {
        existingFile == .refused && code == EEXIST
            ? DestinationExistsError() as any Error : AtomicWriteError(couldNot: .replace, destination, code: code)
    }

    /// Exchange two files, thus each one is at the path of the other one.
    ///
    /// The exchange is one atomic step. A filesystem that has no such step, for
    /// example exFAT, gets ``exchangeWithRenames(_:with:steps:)``.
    ///
    /// - Parameters:
    ///   - source: the first file.
    ///   - destination: the second file, which must be a regular file. A folder
    ///     is refused, thus a write never moves a folder out of its place.
    ///   - steps: the file system calls.
    /// - Returns: the identity of the file that is now at the destination, or
    ///   `nil` when it cannot be read.
    /// - Throws: a ``DestinationExistsError`` or an ``AtomicWriteError`` when the
    ///   destination is not a regular file or when the exchange fails. The two
    ///   files then stay in place. If one of them cannot be put back,
    ///   ``AtomicWriteError/leftFiles`` tells where it is.
    @discardableResult
    static func exchange(
        _ source: URL, with destination: URL, steps: RenameSteps = .system
    ) throws -> FileIdentity? {
        try requireRegularFile(at: destination, to: .replace)
        let identity = FileIdentity(at: source)
        guard let code = steps.rename(source, destination, UInt32(RENAME_SWAP)) else { return identity }
        guard code == ENOTSUP else {
            throw AtomicWriteError(couldNot: .replace, destination, code: code)
        }
        return try exchangeWithRenames(source, with: destination, steps: steps)
    }

    /// Check that a regular file is at a path.
    ///
    /// - Parameters:
    ///   - url: the path.
    ///   - operation: what the caller does with the file, for the error.
    /// - Throws: an ``AtomicWriteError`` when nothing is there, or when a folder
    ///   or another item is there.
    static func requireRegularFile(at url: URL, to operation: AtomicWriteError.Operation) throws {
        var status = stat()
        guard lstat(url.path, &status) == 0 else {
            throw AtomicWriteError(couldNot: operation, url, code: errno)
        }
        guard status.st_mode & S_IFMT == S_IFREG else {
            throw AtomicWriteError(couldNot: operation, url, reason: "it is not a regular file")
        }
    }

    /// Exchange two files on a filesystem that has no atomic exchange, with
    /// three renames. For a moment, nothing is at `destination`. A file that
    /// another writer makes there in that moment is not replaced: the exchange
    /// fails.
    ///
    /// - Parameters:
    ///   - source: the first file, which is a temporary file of this call. No
    ///     other writer uses its path.
    ///   - destination: the second file.
    ///   - steps: the file system calls.
    /// - Returns: the identity of the file that is now at the destination, or
    ///   `nil` when it cannot be read.
    /// - Throws: the error of the rename that failed. The renames before it are
    ///   then undone. If an undo fails, an ``AtomicWriteError`` tells where the
    ///   original file is.
    private static func exchangeWithRenames(
        _ source: URL, with destination: URL, steps: RenameSteps
    ) throws -> FileIdentity? {
        let aside = hiddenTemporaryURL(beside: destination)
        try rename(destination, onto: aside, existingFile: .replaced, steps: steps)
        let identity: FileIdentity?
        do {
            identity = try rename(source, onto: destination, existingFile: .refused, steps: steps)
        } catch {
            throw restore(destination, from: aside, after: error, steps: steps)
        }
        do {
            try rename(aside, onto: source, existingFile: .replaced, steps: steps)
            return identity
        } catch {
            switch occupant(of: destination, expecting: identity) {
            case .nothing:
                break
            case .ownFile:
                do {
                    try rename(destination, onto: source, existingFile: .replaced, steps: steps)
                } catch let undoError {
                    throw AtomicWriteError(
                        error, undoError: undoError,
                        leaving: [.newFile(at: destination), .original(of: destination, at: aside)])
                }
            case .otherFile, .unknown:
                throw AtomicWriteError(error, leaving: [.original(of: destination, at: aside)])
            }
            throw restore(destination, from: aside, after: error, steps: steps)
        }
    }

    /// Put the original file of an exchange that failed back. It does not
    /// replace a file that another writer made at the path.
    ///
    /// - Parameters:
    ///   - destination: the path of the original file.
    ///   - aside: the path where the original file is.
    ///   - error: the error of the exchange.
    ///   - steps: the file system calls.
    /// - Returns: the error of the exchange. If the original file stays at the
    ///   other path, the error tells it, and why.
    private static func restore(
        _ destination: URL, from aside: URL, after error: any Error, steps: RenameSteps
    ) -> any Error {
        do {
            try rename(aside, onto: destination, existingFile: .refused, steps: steps)
            return error
        } catch let restoreError {
            return AtomicWriteError(
                error, undoError: restoreError, leaving: [.original(of: destination, at: aside)])
        }
    }

    /// Remove one file. It never removes a folder.
    ///
    /// - Parameters:
    ///   - url: the file.
    ///   - allowsMissingFile: whether a path with no file is not a failure.
    /// - Throws: an ``AtomicWriteError`` when the file cannot be removed.
    static func unlinkFile(at url: URL, allowsMissingFile: Bool = false) throws {
        guard unlink(url.path) != 0 else { return }
        let code = errno
        guard allowsMissingFile && code == ENOENT else {
            throw AtomicWriteError(couldNot: .remove, url, code: code)
        }
    }

    // MARK: Permission preservation

    /// The permission bits (`mode & 0o777`) of `url` when it already exists, else `nil`.
    ///
    /// - Parameter url: the file URL to inspect.
    /// - Returns: the permission bits when the file exists and can be stat-ed,
    ///   or `nil` when it does not exist (a fresh write, with nothing to preserve).
    private static func existingPermissionBits(of url: URL) -> mode_t? {
        var status = stat()
        guard stat(url.path, &status) == 0 else { return nil }
        return status.st_mode & permissionBitMask
    }

    /// Re-apply permission `bits` to `url`.
    ///
    /// - Parameters:
    ///   - bits: the permission bits to set.
    ///   - url: the file URL to change.
    /// - Throws: an ``AtomicWriteError`` when `chmod` fails.
    private static func applyPermissionBits(_ bits: mode_t, to url: URL) throws {
        let result = url.path.withCString { chmod($0, bits) }
        guard result == 0 else {
            throw AtomicWriteError(couldNot: .applyPermissions, url, code: errno)
        }
    }

    /// The mask selecting the user/group/other permission bits from a file mode.
    private static let permissionBitMask: mode_t = 0o777

    // MARK: Encoding detection and re-encode

    /// A text encoding the operations detect and preserve across a rewrite.
    ///
    /// Limited to the byte-order-mark-aware UTF-8 forms the file operations
    /// support; the raw name reads directly into an operation result's
    /// encoding field.
    enum TextEncoding: String, Sendable {
        /// UTF-8 with no byte-order mark.
        case utf8 = "utf-8"

        /// UTF-8 preceded by a byte-order mark.
        case utf8WithByteOrderMark = "utf-8 bom"
    }

    /// Decoded text paired with the encoding it was decoded from.
    ///
    /// Re-encoding ``text`` with ``encoding`` via ``AtomicWriter/encode(_:as:)``
    /// reproduces the original bytes, thus an edit can preserve the file's
    /// encoding without inspecting the raw bytes again.
    struct DecodedText: Sendable {
        /// The detected encoding of the source bytes.
        let encoding: TextEncoding

        /// The decoded text, with any byte-order mark stripped.
        let text: String
    }

    /// The first byte of the UTF-8 byte-order mark. Its value is `0xEF`.
    private static let utf8ByteOrderMarkFirstByte: UInt8 = 0xEF

    /// The second byte of the UTF-8 byte-order mark. Its value is `0xBB`.
    private static let utf8ByteOrderMarkSecondByte: UInt8 = 0xBB

    /// The third byte of the UTF-8 byte-order mark. Its value is `0xBF`.
    private static let utf8ByteOrderMarkThirdByte: UInt8 = 0xBF

    /// The UTF-8 byte-order mark bytes (`EF BB BF`).
    private static let utf8ByteOrderMark: [UInt8] = [
        utf8ByteOrderMarkFirstByte,
        utf8ByteOrderMarkSecondByte,
        utf8ByteOrderMarkThirdByte,
    ]

    /// Decode file bytes to text, detecting the encoding from a leading byte-order mark.
    ///
    /// Bytes beginning with the UTF-8 byte-order mark decode as
    /// ``TextEncoding/utf8WithByteOrderMark`` with the mark stripped from the
    /// returned text; all other bytes are decoded as plain
    /// ``TextEncoding/utf8``. Bytes that are not valid UTF-8 (a binary file)
    /// yield `nil` rather than a lossy decode.
    ///
    /// - Parameter data: the raw file bytes.
    /// - Returns: the decoded text and its encoding, or `nil` when the bytes
    ///   are not valid UTF-8.
    static func decode(_ data: Data) -> DecodedText? {
        if data.starts(with: utf8ByteOrderMark) {
            return decodeAsUTF8(from: data.dropFirst(utf8ByteOrderMark.count), encoding: .utf8WithByteOrderMark)
        }
        return decodeAsUTF8(from: data, encoding: .utf8)
    }

    /// The decoded text of the file at `url`, or `nil` when it is absent, unreadable, or not text.
    ///
    /// The best-effort read behind the change projection: the bytes a `write
    /// file` is about to clobber, or the bytes a patch's Delete is about to
    /// remove. It never throws and never fails a mutation — a missing,
    /// unreadable, or binary (undecodable) file yields `nil`, which the
    /// projection reports as text it could not capture rather than as an
    /// empty file.
    ///
    /// - Parameter url: the file to read.
    /// - Returns: the decoded text, or `nil`.
    static func decodedText(at url: URL) -> String? {
        (try? Data(contentsOf: url)).flatMap { decode($0)?.text }
    }

    /// Decode UTF-8 bytes, tagging the result with the encoding they came from.
    ///
    /// The guard-decode-return pattern shared by both branches of
    /// ``decode(_:)``: bytes that are not valid UTF-8 (a binary file) yield
    /// `nil` rather than a lossy decode.
    ///
    /// - Parameters:
    ///   - data: the UTF-8 bytes to decode, with any byte-order mark already stripped.
    ///   - encoding: the encoding to pair the decoded text with.
    /// - Returns: the decoded text paired with `encoding`, or `nil` when the
    ///   bytes are not valid UTF-8.
    private static func decodeAsUTF8(from data: Data, encoding: TextEncoding) -> DecodedText? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        return DecodedText(encoding: encoding, text: text)
    }

    /// Encode `text` as `encoding`, re-applying a byte-order mark when required.
    ///
    /// The inverse of ``decode(_:)``: encoding decoded text with its detected
    /// encoding reproduces the original bytes.
    ///
    /// - Parameters:
    ///   - text: the text to encode.
    ///   - encoding: the encoding to produce.
    /// - Returns: the encoded bytes.
    static func encode(_ text: String, as encoding: TextEncoding) -> Data {
        var data = Data()
        if encoding == .utf8WithByteOrderMark {
            data.append(contentsOf: utf8ByteOrderMark)
        }
        data.append(Data(text.utf8))
        return data
    }

    // MARK: Line-ending detection

    /// The line-ending convention of a text.
    ///
    /// The raw name reads directly into an operation result's line-ending field.
    enum LineEnding: String, Sendable {
        /// Every line ends with a line feed (`\n`).
        case lineFeed = "lf"

        /// Every line ends with a carriage return then a line feed (`\r\n`).
        case carriageReturnLineFeed = "crlf"

        /// Every line ends with a bare carriage return (`\r`).
        case carriageReturn = "cr"

        /// Lines end with more than one distinct terminator.
        case mixed = "mixed"
    }

    /// The terminator strings that map to each single-convention ``LineEnding``.
    ///
    /// Detection is data, not control flow: the set of distinct terminators
    /// is looked up here, thus recognizing a convention and reporting `mixed`
    /// share one code path and cannot drift apart.
    private static let lineEndingByTerminator: [String: LineEnding] = [
        "\n": .lineFeed,
        "\r\n": .carriageReturnLineFeed,
        "\r": .carriageReturn,
    ]

    /// Detect the line-ending convention of `text`.
    ///
    /// Reuses ``FileLines/splitLines(_:)`` — the single line model the line
    /// numbers count against — to collect the distinct terminators present.
    /// Text with a single terminator kind reports that convention; text with
    /// more than one reports ``LineEnding/mixed``; text with no line breaks
    /// reports `nil`.
    ///
    /// - Parameter text: the text to inspect.
    /// - Returns: the detected line ending, or `nil` when `text` has no line breaks.
    static func detectLineEnding(in text: String) -> LineEnding? {
        var terminators: Set<String> = []
        for line in FileLines.splitLines(text) where !line.terminator.isEmpty {
            terminators.insert(line.terminator)
        }
        guard let onlyTerminator = terminators.first else { return nil }
        return terminators.count == 1 ? lineEndingByTerminator[onlyTerminator] : .mixed
    }
}

extension AtomicWriter.ExistingFileRule {
    /// The flags of `renamex_np` for the rule.
    fileprivate var renameFlags: UInt32 {
        switch self {
        case .replaced: 0
        case .refused: UInt32(RENAME_EXCL)
        }
    }
}

/// A failed step of a write: the operation, the path, the cause, and the files
/// that the step leaves.
///
/// Thrown by ``AtomicWriter`` and ``FileTransaction``; the operations layer
/// catches it and returns a corrective message rather than propagating a throw
/// out of a verb. The error keeps each path as a location. Thus the code that
/// makes the message selects the form of the paths, and ``PathCorrective`` makes
/// the text.
struct AtomicWriteError: CustomNSError, CustomStringConvertible {
    /// What a step does with a file. The raw value is the text of the step in a
    /// message, after `could not`.
    enum Operation: String, Sendable {
        /// Puts a file at the path.
        case replace = "replace"
        /// Removes the file.
        case remove = "remove"
        /// Reads what is at the path.
        case read = "read"
        /// Gives the file the permission bits of the file that it replaces.
        case applyPermissions = "re-apply permissions to"
    }

    /// Why a step failed.
    fileprivate indirect enum Cause: Sendable {
        /// The operation on the file at a location failed for a reason.
        case operation(Operation, URL, reason: String)

        /// A cause that has only a text, with no path.
        case text(String)

        /// A step failed, and the undo of the step failed too.
        case failedUndo(of: Cause, undo: Cause)

        /// The text of the cause.
        ///
        /// - Parameter shownPath: gives the path of a location that the reader sees.
        /// - Returns: the text.
        func text(shownPath: (URL) -> String) -> String {
            switch self {
            case .operation(let operation, let url, let reason):
                "could not \(operation.rawValue) \(shownPath(url)): \(reason)"
            case .text(let text):
                text
            case .failedUndo(let cause, let undo):
                "\(cause.text(shownPath: shownPath)); the undo failed: \(undo.text(shownPath: shownPath))"
            }
        }
    }

    /// Why the step failed.
    fileprivate let cause: Cause

    /// The files that the call leaves at a path where the caller does not expect them.
    let leftFiles: [AtomicWriter.LeftFile]

    /// The `errno` of the failure for the log, or ``unknownCode``.
    let errorCode: Int

    /// The code of a failure that has no `errno`.
    private static let unknownCode = 0

    /// What failed, with the place of each file of ``leftFiles`` and with
    /// absolute paths.
    var description: String {
        PathCorrective.message(writeFailureReason(), leftFiles: leftFiles)
    }

    /// Creates the error of an operation that the system refused.
    ///
    /// - Parameters:
    ///   - operation: the operation.
    ///   - url: the location of the file.
    ///   - code: the `errno` of the failure.
    init(couldNot operation: Operation, _ url: URL, code: Int32) {
        cause = .operation(operation, url, reason: String(cString: strerror(code)))
        leftFiles = []
        errorCode = Int(code)
    }

    /// Creates the error of an operation that a check refused.
    ///
    /// - Parameters:
    ///   - operation: the operation.
    ///   - url: the location of the file.
    ///   - reason: why the check refused it, with no path.
    init(couldNot operation: Operation, _ url: URL, reason: String) {
        cause = .operation(operation, url, reason: reason)
        leftFiles = []
        errorCode = Self.unknownCode
    }

    /// Creates the error of a call that failed and that leaves files.
    ///
    /// - Parameters:
    ///   - error: the error of the call. Its own files stay in the new error.
    ///   - undoError: the error of the undo of the call, or `nil` when no undo
    ///     failed. Its own files stay in the new error too.
    ///   - files: the files that the call leaves.
    fileprivate init(_ error: any Error, undoError: (any Error)? = nil, leaving files: [AtomicWriter.LeftFile]) {
        cause = undoError.map { .failedUndo(of: error.writeFailureCause, undo: $0.writeFailureCause) }
            ?? error.writeFailureCause
        leftFiles = error.leftFiles + (undoError?.leftFiles ?? []) + files
        errorCode = (error as NSError).code
    }
}

extension Error {
    /// Why a write failed.
    fileprivate var writeFailureCause: AtomicWriteError.Cause {
        switch self {
        case let error as AtomicWriteError: error.cause
        case is AtomicWriter.DestinationExistsError: .text("another writer made a file at the path during the write")
        default: .text(localizedDescription)
        }
    }

    /// Why a write failed, as text for the caller, with no place of a file of
    /// ``leftFiles``.
    ///
    /// - Parameter shownPath: gives the path of a location that the reader
    ///   sees. The default is the absolute path.
    /// - Returns: the text.
    func writeFailureReason(shownPath: (URL) -> String = \.path) -> String {
        writeFailureCause.text(shownPath: shownPath)
    }

    /// The files that a write that failed leaves at a path where the caller
    /// does not expect them. An error of another type leaves none.
    var leftFiles: [AtomicWriter.LeftFile] {
        switch self {
        case let error as AtomicWriteError: error.leftFiles
        case let error as AtomicWriter.DestinationExistsError: error.leftFiles
        default: []
        }
    }
}
