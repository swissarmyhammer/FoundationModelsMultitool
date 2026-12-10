// `FolderEntryWatch` — a watch of a folder that ends when the folder holds a
// file whose name has a suffix, or when the folder does not read.
//
// A test that must know that the code under test made a file waits on this
// watch, and not on a poll of the folder. The watch is an event of the
// kernel: a kqueue vnode source (`EVFILT_VNODE`, `NOTE_WRITE`) on the folder.
// The kernel sends `NOTE_WRITE` for a folder when an entry is added to it or
// removed from it. The watch reads the folder at each event, and one time
// when the registration of the source is complete (the registration handler
// of the source). Thus a file that the code made before the registration is
// not lost: that read sees it.
//
// No time is in this file. No clock, no sleep and no poll ends the watch.

import Darwin
import Dispatch
import Foundation

/// A watch of a folder that ends when the folder holds a file whose name has
/// a suffix.
///
/// The watch also ends when the folder does not read: a wait on it then does
/// not stay open with no end. Thus the caller checks the folder after the
/// watch ended.
///
/// The source of the watch stays until ``stop()``. A test calls ``stop()`` at
/// its end, for example in a `defer`.
final class FolderEntryWatch {
    /// The queue on which each folder source calls its handlers.
    private static let queue = DispatchQueue(label: "FolderEntryWatch")

    /// The error when the folder does not open for the watch.
    struct FolderNotOpened: Error {
        /// The `errno` of the `open` call.
        let code: Int32
    }

    /// The gate that opens when the watch ended: the folder holds a file with
    /// the suffix, or the folder did not read.
    let ended: TestGate

    /// The source that gets the events of the folder.
    private let source: any DispatchSourceFileSystemObject

    /// Starts the watch of `folder`.
    ///
    /// - Parameters:
    ///   - folder: The folder to watch. It must exist.
    ///   - suffix: The end of the name of the file to wait for, for example
    ///     `.body`.
    /// - Throws: ``FolderNotOpened`` when the folder does not open.
    init(folder: URL, suffix: String) throws {
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { throw FolderNotOpened(code: errno) }
        let ended = TestGate()
        self.ended = ended
        let readFolder: @Sendable () -> Void = {
            Self.endIfFound(in: folder, suffix: suffix, ended: ended)
        }
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: .write, queue: Self.queue)
        source.setEventHandler(handler: readFolder)
        source.setRegistrationHandler(handler: readFolder)
        source.setCancelHandler { close(descriptor) }
        source.resume()
    }

    /// Stops the source of the watch. A second call does nothing.
    func stop() {
        source.cancel()
    }

    /// Opens `ended` when `folder` holds a file whose name has `suffix`, or
    /// when `folder` does not read.
    ///
    /// - Parameters:
    ///   - folder: The watched folder.
    ///   - suffix: The end of the name of the file to wait for.
    ///   - ended: The gate to open.
    private static func endIfFound(in folder: URL, suffix: String, ended: TestGate) {
        do {
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            if names.contains(where: { $0.hasSuffix(suffix) }) {
                ended.open()
            }
        } catch {
            ended.open()
        }
    }
}
