// `FolderTreeWatch` — one FSEvents stream over a folder tree, for the change
// feed of the `files` GraphQL endpoint (MT-11).
//
// The stream tells only that something under the folder changed. It gives no
// paths to the feed: the feed reads the tree again and compares it, so an
// event that FSEvents joins with another, or a change in an ignored folder,
// costs one read and gives a correct change. FSEvents joins the events of
// ``FolderTreeWatch/latency`` into one call.
//
// The system decides when it gives an event. On a busy machine, a program with
// only FSEvents streams got no event for a new file in 75 seconds (measured on
// 2026-12-06, task `^2rh1e53`).
//
// The system gives a limited number of FSEvents streams to all processes, so
// the endpoint starts its stream only at the first `cursor` or `changes`
// call: a session that no client reads has no stream.

import CoreServices
import Foundation

/// A running FSEvents stream over a folder tree. The release of the last
/// reference stops the stream.
///
/// The type is `@unchecked Sendable`: the stream and the callback box do not
/// change after `init`, and FSEvents calls the box on its own serial queue.
/// The compiler cannot check an FSEvents reference.
final class FolderTreeWatch: @unchecked Sendable {  // swiftlint:disable:this no_unchecked_sendable
    /// Starts the watch of a folder tree: `onChange` is called after each
    /// change under `root`, on a queue of the watch. It gives `nil` when the
    /// watch cannot start.
    typealias Starter = @Sendable (_ root: URL, _ onChange: @escaping @Sendable () -> Void) -> FolderTreeWatch?

    /// The time in seconds that FSEvents collects the events of a burst
    /// before it calls the watch one time.
    static let latency: CFTimeInterval = 0.3

    /// The FSEvents watch of the system.
    static let fileSystemEvents: Starter = { root, onChange in
        FolderTreeWatch(root: root, onChange: onChange)
    }

    /// The callback of the stream, which FSEvents calls on ``queue``.
    private final class Callback: Sendable {
        /// The change handler of the watch.
        let onChange: @Sendable () -> Void

        /// Makes the callback.
        ///
        /// - Parameter onChange: The change handler of the watch.
        init(onChange: @escaping @Sendable () -> Void) {
            self.onChange = onChange
        }
    }

    /// The running stream.
    let stream: FSEventStreamRef

    /// The serial queue on which FSEvents calls the callback.
    private let queue = DispatchQueue(label: "FoundationModelsMultitool.FolderTreeWatch")

    /// The callback that the stream holds, retained until the stream stops.
    private let callback: Unmanaged<Callback>

    /// Starts a stream over a folder tree. The stream asks for each event after
    /// the call of this initializer.
    ///
    /// The stream starts at the id of the newest event, and not at
    /// `kFSEventStreamEventIdSinceNow`. With an id, the system first gives the
    /// events from the id to the moment when it is ready, and then tells that
    /// they are complete. Thus the start has no time with no watch. The last call
    /// is not a change, and the feed finds no difference for it.
    ///
    /// - Parameters:
    ///   - root: The folder tree.
    ///   - onChange: Called after each change under `root`.
    /// - Returns: `nil` when FSEvents cannot make or start the stream. The
    ///   failure goes to the log, and the feed then gives no change.
    private init?(root: URL, onChange: @escaping @Sendable () -> Void) {
        let callback = Unmanaged.passRetained(Callback(onChange: onChange))
        var context = FSEventStreamContext(
            version: 0, info: callback.toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let created = FSEventStreamCreate(
            kCFAllocatorDefault, Self.handleEvents, &context, [root.path] as CFArray,
            FSEventsGetCurrentEventId(), Self.latency,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer))
        guard let stream = created else {
            callback.release()
            MultitoolTelemetry.logger.error("FSEvents cannot make a stream; the files endpoint gives no change.")
            return nil
        }
        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            callback.release()
            MultitoolTelemetry.logger.error("FSEvents cannot start a stream; the files endpoint gives no change.")
            return nil
        }
        self.stream = stream
        self.callback = callback
    }

    /// Stops the stream, and releases the callback.
    ///
    /// A call of the callback can be in progress on ``queue``. Thus the release
    /// is a later step of the same serial queue.
    deinit {
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        queue.async { [callback] in callback.release() }
    }

    /// The C callback of each stream: it calls the change handler of the
    /// callback box that the context of the stream holds.
    private static let handleEvents: FSEventStreamCallback = { _, info, _, _, _, _ in
        guard let info else {
            return
        }
        Unmanaged<Callback>.fromOpaque(info).takeUnretainedValue().onChange()
    }
}
