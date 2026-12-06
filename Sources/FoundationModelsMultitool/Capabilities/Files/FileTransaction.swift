// `FileTransaction` — the steps of one multi-file write, each of which can be
// undone.
//
// `PatchEngine` commits a patch with more than one rename. The file system has
// no operation that does them all together, so a step can fail after other
// steps changed the disk. Each step of this type keeps the file that it
// replaces or removes, and the undo puts that file back with a rename. The undo
// copies no bytes, so it needs no space on the disk, and the file keeps its
// attributes.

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
    }

    /// One step that changed the disk.
    private enum Step {
        /// The step made a file at a free path.
        case made(URL)

        /// The step replaced a file.
        case replaced(KeptFile)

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
            case .replaced(let kept), .removed(let kept): kept
            }
        }
    }

    /// Creates a transaction with no steps.
    init() {}

    /// Puts the bytes of a staged write at its destination.
    ///
    /// - Parameters:
    ///   - staged: The staged write.
    ///   - existingFile: ``AtomicWriter/ExistingFileRule/refused`` makes a file
    ///     at a free path. ``AtomicWriter/ExistingFileRule/replaced`` replaces
    ///     the regular file that is there.
    /// - Throws: An ``AtomicWriter/DestinationExistsError`` when something is
    ///   at a path that must be free, or an ``AtomicWriteError`` for another
    ///   failure. A step that throws changes nothing at the destination.
    mutating func commit(_ staged: AtomicWriter.StagedWrite, existingFile: AtomicWriter.ExistingFileRule) throws {
        switch existingFile {
        case .refused:
            try staged.commit(existingFile: .refused)
            steps.append(.made(staged.destinationURL))
        case .replaced:
            try AtomicWriter.exchange(staged.temporaryURL, with: staged.destinationURL)
            steps.append(.replaced(KeptFile(original: staged.destinationURL, keptAt: staged.temporaryURL)))
        }
    }

    /// Removes a file: renames it to a hidden name in the same folder, where
    /// it stays until ``finish()``.
    ///
    /// - Parameter url: The file.
    /// - Throws: The error of the rename. The file then stays at its path.
    mutating func remove(_ url: URL) throws {
        let keptAt = AtomicWriter.hiddenTemporaryURL(beside: url)
        try AtomicWriter.rename(url, onto: keptAt, existingFile: .refused)
        steps.append(.removed(KeptFile(original: url, keptAt: keptAt)))
    }

    /// Undoes the last step that is not undone. It does nothing when there is
    /// no such step.
    ///
    /// The undo of a remove does not replace a file that another writer made
    /// at the path: it fails, and the removed file stays in ``keptFiles``.
    ///
    /// - Throws: The error of the file system. The step then stays in the
    ///   transaction.
    mutating func undoLast() throws {
        guard let step = steps.last else { return }
        switch step {
        case .made(let url):
            try AtomicWriter.unlinkFile(at: url)
        case .replaced(let kept):
            try AtomicWriter.rename(kept.keptAt, onto: kept.original, existingFile: .replaced)
        case .removed(let kept):
            try AtomicWriter.rename(kept.keptAt, onto: kept.original, existingFile: .refused)
        }
        steps.removeLast()
    }

    /// Ends the transaction: deletes the files that the steps replaced or
    /// removed. No step can be undone after this call.
    mutating func finish() {
        for kept in keptFiles {
            try? AtomicWriter.unlinkFile(at: kept.keptAt)
        }
        steps = []
    }
}
