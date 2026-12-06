// `FileTransaction` — the steps of one multi-file write, each of which can be
// undone.
//
// `PatchEngine` commits a patch with more than one rename. The file system has
// no operation that does them all together, so a step can fail after other
// steps changed the disk. Each step of this type keeps the file that it
// replaces or removes, and the undo puts that file back with a rename. The undo
// copies no bytes, so it needs no space on the disk, and the file keeps its
// attributes. Only a file system that has no exclusive rename, for example
// exFAT, copies a removed file back.

import Foundation

/// The ordered steps of one multi-file write, each of which can be undone.
///
/// Call ``commit(_:existingFile:)`` and ``remove(_:)`` for the steps. Then call
/// ``finish()`` to delete the files that the steps replaced or removed, or call
/// ``undoLast()`` for each step, the last step first.
struct FileTransaction {
    /// The file that a step replaced or removed, and where the step keeps it.
    struct KeptFile: Equatable {
        /// The path where the file was.
        let original: URL

        /// The path where the file is until the transaction ends.
        let keptAt: URL

        /// The file, as a file that a call leaves.
        var leftFile: AtomicWriter.LeftFile { .original(of: original, at: keptAt) }
    }

    /// One step that changed the disk.
    private enum Step {
        /// The step made a file at a free path. The identity is `nil` when it
        /// cannot be read.
        case made(URL, AtomicWriter.FileIdentity?)

        /// The step replaced a file. The identity is that of the new file, or
        /// `nil` when it cannot be read.
        case replaced(KeptFile, AtomicWriter.FileIdentity?)

        /// The step removed a file.
        case removed(KeptFile)
    }

    /// The steps that changed the disk and that are not undone, in their order.
    private var steps: [Step] = []

    /// The files that the steps replaced or removed, in the order of the steps.
    var keptFiles: [KeptFile] {
        steps.compactMap { step in
            switch step {
            case .made: nil
            case .replaced(let kept, _), .removed(let kept): kept
            }
        }
    }

    /// The file system calls of the steps.
    private let renameSteps: AtomicWriter.RenameSteps

    /// Creates a transaction with no steps.
    ///
    /// - Parameter renameSteps: The file system calls of the steps.
    init(renameSteps: AtomicWriter.RenameSteps = .system) {
        self.renameSteps = renameSteps
    }

    /// Puts the bytes of a staged write at its destination.
    ///
    /// - Parameters:
    ///   - staged: The staged write.
    ///   - existingFile: ``AtomicWriter/ExistingFileRule/refused`` makes a file
    ///     at a free path. ``AtomicWriter/ExistingFileRule/replaced`` replaces
    ///     the regular file that is there.
    /// - Throws: An ``AtomicWriter/DestinationExistsError`` when something is
    ///   at a path that must be free, or an ``AtomicWriteError`` for another
    ///   failure. A step that throws changes nothing at the destination. If it
    ///   cannot put a file back, ``AtomicWriteError/leftFiles`` tells where the
    ///   file is.
    mutating func commit(_ staged: AtomicWriter.StagedWrite, existingFile: AtomicWriter.ExistingFileRule) throws {
        switch existingFile {
        case .refused:
            let identity = try staged.commit(existingFile: .refused, steps: renameSteps)
            steps.append(.made(staged.destinationURL, identity))
        case .replaced:
            let identity = try AtomicWriter.exchange(
                staged.temporaryURL, with: staged.destinationURL, steps: renameSteps)
            steps.append(
                .replaced(KeptFile(original: staged.destinationURL, keptAt: staged.temporaryURL), identity))
        }
    }

    /// Removes a file: renames it to a hidden name in the same folder, where
    /// it stays until ``finish()``.
    ///
    /// - Parameter url: The file, which must be a regular file. A folder is
    ///   refused, because ``finish()`` removes only files.
    /// - Throws: The error of the check or of the rename. The file then stays
    ///   at its path.
    mutating func remove(_ url: URL) throws {
        try AtomicWriter.requireRegularFile(at: url, to: .remove)
        let keptAt = AtomicWriter.hiddenTemporaryURL(beside: url)
        // The name is new, so nothing is there to replace, and the rename needs
        // no flags.
        if let code = renameSteps.rename(url, keptAt, 0) {
            throw AtomicWriteError(couldNot: .remove, url, code: code)
        }
        steps.append(.removed(KeptFile(original: url, keptAt: keptAt)))
    }

    /// Undoes the last step that is not undone. It does nothing when there is
    /// no such step.
    ///
    /// The undo never removes or replaces a file that another writer put at
    /// the path. A new file that another writer replaced is gone, so there is
    /// nothing to undo. A replaced or removed file cannot go back then: the
    /// undo fails, and the file stays in ``keptFiles``.
    ///
    /// - Throws: An ``AtomicWriter/DestinationExistsError`` when the file of
    ///   another writer is at the path, or the error of the file system. The
    ///   step then stays in the transaction.
    mutating func undoLast() throws {
        guard let step = steps.last else { return }
        switch step {
        case .made(let url, let identity):
            switch AtomicWriter.occupant(of: url, expecting: identity) {
            case .nothing, .otherFile: break
            case .ownFile: try AtomicWriter.unlinkFile(at: url)
            case .unknown:
                throw AtomicWriteError(
                    couldNot: .read, url, reason: "the file system does not tell if another writer replaced it")
            }
        case .replaced(let kept, let identity):
            // With the rule `refused`, a file that is there makes the undo fail.
            let isOwnFile = AtomicWriter.occupant(of: kept.original, expecting: identity) == .ownFile
            try AtomicWriter.rename(
                kept.keptAt, onto: kept.original, existingFile: isOwnFile ? .replaced : .refused, steps: renameSteps)
        case .removed(let kept):
            try AtomicWriter.rename(kept.keptAt, onto: kept.original, existingFile: .refused, steps: renameSteps)
        }
        steps.removeLast()
    }

    /// Ends the transaction: deletes the files that the steps replaced or
    /// removed. No step can be undone after this call.
    ///
    /// A file that cannot be deleted does not stop the delete of the others.
    ///
    /// - Returns: The files that cannot be deleted. They stay at their hidden
    ///   paths.
    mutating func finish() -> [AtomicWriter.LeftFile] {
        defer { steps = [] }
        return keptFiles.flatMap { AtomicWriter.removeTemporaryFile($0.leftFile) }
    }
}
