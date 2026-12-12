// `InheritablePipe` — a pipe whose two ends a later `exec` of this process
// keeps open, as a descriptor of another spawn in flight does.
//
// A host that starts one child while another start is between its `pipe(2)`
// and its `close(2)` holds an end of the pipe of the other child, with no
// `FD_CLOEXEC` mark on it. A child that this process spawns in that window
// inherits the end, and the reader of that other pipe never reads the end of
// the stream. The race cannot be timed in a test, thus the test holds such an
// end itself, with no race: it makes the pipe, starts the child it checks, and
// then closes the write end. When the child kept a copy, the read end gets no
// end of the stream.
//
// The file does not import `Testing`, like the other files of this product.

import Foundation

/// One pipe with no close-on-exec mark on either end.
final class InheritablePipe: @unchecked Sendable {

    /// The read end of the pipe.
    private let readFd: Int32

    /// The write end of the pipe, or -1 once ``closeWriteEnd()`` closed it.
    private var writeFd: Int32

    /// The wait of ``endsWithinOneSecond()`` for the end of the stream, in
    /// milliseconds.
    private static let endWaitMilliseconds: Int32 = 1_000

    /// Makes the pipe.
    ///
    /// - Throws: The `errno` of `pipe(2)`, as a `POSIXError`, when it fails.
    init() throws {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        readFd = fds[0]
        writeFd = fds[1]
    }

    /// Closes the write end held by this process, one time. Each other copy
    /// of it, in a child, stays open.
    func closeWriteEnd() {
        guard writeFd >= 0 else { return }
        close(writeFd)
        writeFd = -1
    }

    /// Waits for the end of the stream: the read end reads no byte, because no
    /// process holds a write end any more.
    ///
    /// - Returns: `true` when the stream ended within one second, `false`
    ///   when a process still holds a write end after that.
    func endsWithinOneSecond() -> Bool {
        var watched = pollfd(fd: readFd, events: Int16(POLLIN), revents: 0)
        guard poll(&watched, 1, Self.endWaitMilliseconds) > 0 else { return false }
        var byte: UInt8 = 0
        return read(readFd, &byte, 1) == 0
    }

    deinit {
        close(readFd)
        if writeFd >= 0 { close(writeFd) }
    }
}
