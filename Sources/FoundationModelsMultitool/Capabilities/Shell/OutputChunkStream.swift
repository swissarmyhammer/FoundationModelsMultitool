// `ShellOutputChunkStream` — the live view of the output of a shell run, for a
// host outside this module.
//
// Each other read-back path of the shell capability answers after the fact: the
// files of `ShellCommandOutput`, `tools.shell.getLines`,
// `tools.shell.grepHistory`, the tail of the execute operation. A host that must show a build log while the
// child writes it needs the bytes now. This file is that one path, and it is
// the one place of the shell capability that carries raw bytes across the
// module boundary.
//
// This is a HOST seam. The model never sees it. A host makes one stream, it
// gives that stream to the shell runner, and it reads the stream with a `for
// await` loop.
//
// eventplan.md § "Consolidation of the siblings" states the identity rule of a
// run: the `commandID` of a shell run is its `correlationID` is its
// `completionToken` — one string. Thus each event here carries that string, and
// this file mints no identifier of a kind of its own. `ShellState` keys its
// records on the same string.
//
// Where the bytes come from: the runner reads one raw `(stream, bytes)` chunk
// at a time from its child, in arrival order, and it gives that chunk to `send`
// after it wrote it to the files of the command. Nothing here reads the child, splits a
// line, or puts a chunk in a new order. Thus the order of this stream is the
// order the runner read the chunks in.
//
// This path has no cap. The stored path caps what it takes, because it
// STORES what it takes. The live path stores nothing: the bytes go through to a
// consumer that holds its own scrollback. A cap here would make the live path
// lossy for a second reason, and it would break the one promise the live path
// makes — that the delivered chunks of a run, joined, are the output of that
// run byte for byte. Truncation, binary detection and the placeholder line stay
// with the stored log.
//
// Backpressure is the design constraint of the file. A host reads at its own
// speed, and a host that reads slowly must never stop the child. Thus `send`
// never blocks and never suspends: it puts the event in the queue under a lock,
// and it returns. What bounds the memory is a budget of PENDING BYTES — the
// bytes that went into the queue and that no consumer took yet. While the
// budget is spent, an arriving chunk of bytes GOES AWAY (the new one, and not
// the old one — see `send`), and its size adds to one counter for each pair of
// a run and a stream. That counter becomes one gap event, which stands before
// the next event of that pair that gets through. An event that carries no bytes
// — a gap and a completion marker — never goes away. That is what makes "one
// completion marker for each run" a promise and not an intention.
//
// The snapshot is the other half of the contract. The live view above APPENDS:
// a host draws each chunk onto what it already has, and a gap tells it about
// bytes it will never see. `snapshot(for:)` REPLACES: it gives back everything
// this stream took into storage for a run, as of the call. Thus a host that
// lost bytes to a gap throws its own view away and takes this one instead. The
// snapshot reads the files of the command (`ShellCommandOutput`), and the budget
// never touches them: a chunk that goes away from the live queue stays in the
// files. The two answer different questions — "what got through" against "what
// is stored" — thus they must not share a fate. The files have an honest limit
// of their own, the captured-output cap of the runner, which
// `ShellRawOutput.truncated` reports.
//
// A snapshot loads the full stored output. `outputInfo(for:)` gives the counts
// with no read, and `readOutput(for:stream:from:count:)` reads only a part.

import Foundation
import Synchronization

/// Which of the two output streams of a run a chunk came from.
public enum ShellOutputStream: Hashable, Sendable, CaseIterable {
    /// The standard output of the child.
    case stdout
    /// The standard error of the child.
    case stderr
}

/// One event of the live view of the output of a run.
public struct ShellOutputEvent: Sendable, Equatable {
    /// What the event reports.
    public enum Kind: Sendable, Equatable {
        /// The bytes exactly as the child wrote them to `stream`, in the order
        /// the runner read them.
        ///
        /// No UTF-8 decode, no truncation and no placeholder touches them.
        case output(stream: ShellOutputStream, bytes: [UInt8])

        /// Bytes of `stream` went away, because the consumer fell behind the
        /// budget of pending bytes. See the backpressure rule of
        /// `ShellOutputChunkStream`.
        ///
        /// The event stands where the hole is, thus the events around it stay
        /// continuous with the output of the child. `droppedByteCount` counts
        /// each byte that went away since the previous delivered event of this
        /// run and this stream.
        case gap(stream: ShellOutputStream, droppedByteCount: Int)

        /// The runner is done with this run. No later event carries its
        /// `commandID`.
        ///
        /// This is what tells "the run ended" from "the run is quiet": a run
        /// that takes a long time can write nothing for minutes. The marker
        /// arrives one time for each run, after each chunk of that run, and it
        /// never goes away.
        ///
        /// It is a statement about the STREAM, and not a promise about the
        /// `CommandRecord` of `ShellState`. In practice the two agree: the run
        /// body finalizes the record on each path out of it, an error included.
        /// Thus a host reads the marker as its cue to read the record back for
        /// the authoritative status. A command whose child never started has the
        /// marker and no record.
        case completed
    }

    /// The completion token of the run the event belongs to.
    ///
    /// It is the `correlationID` of each event the run posts, and it is the
    /// token that `status`, `wait` and `cancel` take. Thus a host that holds an
    /// event and a response of the execute operation matches them directly,
    /// with no table between them.
    public let commandID: String

    /// What the event reports.
    public let kind: Kind

    /// Puts `kind` with the run it belongs to.
    ///
    /// - Parameters:
    ///   - commandID: The completion token of the run.
    ///   - kind: What the event reports.
    public init(commandID: String, kind: Kind) {
        self.commandID = commandID
        self.kind = kind
    }
}

/// The stored bytes of one stream, exactly as the child wrote them, with the
/// state of the capture that says how to read them.
///
/// `ShellOutputChunkStream.snapshot(for:)` gives it back.
public struct ShellRawOutput: Sendable, Equatable {
    /// The bytes of the stream, exactly as the child wrote them. No UTF-8
    /// decode, no split into lines, and no binary placeholder touches them.
    public let bytes: [UInt8]

    /// Tells if a chunk of this capture carried binary content (a null byte).
    ///
    /// Information only: the bytes continue to come back after the flag is set.
    public let binaryDetected: Bool

    /// Tells if output is not stored: the store dropped it to stay under its own
    /// cap, or a write failed, for example on a full disk.
    /// `ShellOutputSnapshot.outputLoss` tells the cause.
    ///
    /// After it is `true`, `bytes` holds a part of what the child wrote, and
    /// that part is **not necessarily the first part**: a cut can store fewer
    /// bytes than the cap had room for, and a later chunk can then fit.
    public let truncated: Bool

    /// The cumulative bytes this capture took into storage for the two streams
    /// together. Thus it
    /// can be larger than `bytes.count` after the other stream stored anything.
    public let storedByteCount: Int

    /// The count of each byte of THIS stream that arrived, stored or not.
    ///
    /// It is the byte offset in this stream of the run where `bytes` ends in
    /// the output of the child, also when `truncated` is `true` and `bytes`
    /// has a hole. The contract with the live view: for each stream,
    /// `arrivedByteCount` equals the sum of the byte counts of the `.output`
    /// events plus the `droppedByteCount` of the `.gap` events of that stream,
    /// for each byte that arrived before the snapshot. Each such byte is in
    /// exactly one `.output` event or one `.gap` event, and that event can come
    /// after the snapshot, because the runner stores a chunk first. A gap
    /// for bytes that went away before the snapshot can arrive after the
    /// snapshot, because a gap stands before the next delivered event of its
    /// stream. Thus a host that counts the offset of each event can drop each
    /// later byte below this offset: the snapshot already holds it, or it
    /// went away from the store too.
    public let arrivedByteCount: Int

    /// Puts the stored bytes of one stream with the state of the capture.
    ///
    /// - Parameters:
    ///   - bytes: The bytes of the stream, exactly as the child wrote them.
    ///   - binaryDetected: Tells if this capture saw binary content.
    ///   - truncated: Tells if output is not stored. See ``truncated``.
    ///   - storedByteCount: The cumulative stored bytes of the two streams.
    ///   - arrivedByteCount: The bytes of this stream that arrived, the
    ///     dropped bytes included.
    public init(
        bytes: [UInt8], binaryDetected: Bool, truncated: Bool, storedByteCount: Int,
        arrivedByteCount: Int
    ) {
        self.bytes = bytes
        self.binaryDetected = binaryDetected
        self.truncated = truncated
        self.storedByteCount = storedByteCount
        self.arrivedByteCount = arrivedByteCount
    }

    /// Puts the stored bytes of one stream with the state of the capture, for
    /// a caller that does not know the arrived-byte count.
    ///
    /// This initializer stays for source compatibility. It sets
    /// `arrivedByteCount` to `bytes.count`, which is correct only for a
    /// capture that is not truncated.
    ///
    /// - Parameters:
    ///   - bytes: The bytes of the stream, exactly as the child wrote them.
    ///   - binaryDetected: Tells if this capture saw binary content.
    ///   - truncated: Tells if output is not stored. See ``truncated``.
    ///   - storedByteCount: The cumulative stored bytes of the two streams.
    public init(bytes: [UInt8], binaryDetected: Bool, truncated: Bool, storedByteCount: Int) {
        self.init(
            bytes: bytes, binaryDetected: binaryDetected, truncated: truncated,
            storedByteCount: storedByteCount, arrivedByteCount: bytes.count)
    }
}

/// The stored raw output of one run — the "replace" half of the contract of
/// `ShellOutputChunkStream`, which `snapshot(for:)` gives back.
public struct ShellOutputSnapshot: Sendable, Equatable {
    /// The stored bytes of the standard output, with the state of the capture.
    public let stdout: ShellRawOutput

    /// The stored bytes of the standard error, with the state of the capture.
    public let stderr: ShellRawOutput

    /// The part of this output that is not in its stored lines, or `nil` when
    /// each line is there. For binary content, the bytes here are complete, and
    /// `unstoredByteCount` is 0. A host that replaces its live text with this snapshot must tell it: the
    /// live text can have more than the snapshot.
    public let outputLoss: ShellOutputLoss?

    /// Puts the two streams of one run into one snapshot.
    ///
    /// - Parameters:
    ///   - stdout: The stored bytes and state of the standard output.
    ///   - stderr: The stored bytes and state of the standard error.
    ///   - outputLoss: The part that is not in the stored lines. The default is
    ///     `nil`: each line is there.
    public init(stdout: ShellRawOutput, stderr: ShellRawOutput, outputLoss: ShellOutputLoss? = nil) {
        self.stdout = stdout
        self.stderr = stderr
        self.outputLoss = outputLoss
    }
}

/// The byte counts and the flags of the stored output of one run, which
/// `ShellOutputChunkStream.outputInfo(for:)` gives back with no read of the
/// output.
public struct ShellOutputInfo: Sendable, Equatable {
    /// The counts of one stream.
    public struct Stream: Sendable, Equatable {
        /// The bytes of this stream that are stored, thus the end of what
        /// `readOutput(for:stream:from:count:)` can read.
        public let storedByteCount: Int

        /// The bytes of this stream that arrived, stored or not. See
        /// `ShellRawOutput.arrivedByteCount`.
        public let arrivedByteCount: Int

        /// Puts the counts of one stream together.
        ///
        /// - Parameters:
        ///   - storedByteCount: The bytes that are stored.
        ///   - arrivedByteCount: The bytes that arrived, stored or not.
        public init(storedByteCount: Int, arrivedByteCount: Int) {
            self.storedByteCount = storedByteCount
            self.arrivedByteCount = arrivedByteCount
        }
    }

    /// The counts of the standard output.
    public let stdout: Stream

    /// The counts of the standard error.
    public let stderr: Stream

    /// Tells if a chunk of this output carried binary content (a null byte).
    public let binaryDetected: Bool

    /// Tells if output is not stored, because of the cap of the store or because
    /// of a failed write. See `ShellRawOutput.truncated`.
    public let truncated: Bool

    /// The part of this output that is not in its stored lines, or `nil` when
    /// each line is there.
    public let outputLoss: ShellOutputLoss?

    /// Puts the counts and the flags of one run together.
    ///
    /// The shell makes this value. This initializer is for a test of a host that
    /// shows it.
    ///
    /// - Parameters:
    ///   - stdout: The counts of the standard output.
    ///   - stderr: The counts of the standard error.
    ///   - binaryDetected: Tells if the output has binary content.
    ///   - truncated: Tells if output is not stored.
    ///   - outputLoss: The part that is not in the stored lines. The default is
    ///     `nil`: each line is there.
    public init(
        stdout: Stream, stderr: Stream, binaryDetected: Bool, truncated: Bool, outputLoss: ShellOutputLoss? = nil
    ) {
        self.stdout = stdout
        self.stderr = stderr
        self.binaryDetected = binaryDetected
        self.truncated = truncated
        self.outputLoss = outputLoss
    }
}

/// The live view a host takes of the output of each shell run of the runner it
/// is attached to.
///
/// Make one, give it to the shell capability, and read it:
///
/// ```swift
/// let live = ShellOutputChunkStream()
/// Task {
///     for await event in live {
///         switch event.kind {
///         case .output(let stream, let bytes): render(bytes, from: stream, of: event.commandID)
///         case .gap(_, let dropped): note("\(dropped) bytes went away")
///         case .completed: finish(event.commandID)
///         }
///     }
/// }
/// ```
///
/// **One consumer.** The stream hands each event out one time, in arrival
/// order. Two loops that read at the same time divide the events between them,
/// and neither one sees all of them. Run exactly one loop.
///
/// **How it ends.** Two things end the stream for good, and they are one state
/// (`isFinished`) and not two: a call to `finish()`, and a cancel of the task
/// of the consumer while it reads. After either one, each `send` and each
/// `complete` does nothing. A host that stops listening, and that no cancel
/// stopped, must call `finish()` — `defaultMaxPendingBytes` states what a
/// stream that nobody finishes keeps.
///
/// **Order.** The stream gives the events out in the order the runner read the
/// chunks. Inside one stream (stdout or stderr) of one run, that is always the
/// order the child wrote to that stream: one reader drains it in sequence.
/// Across the two streams of one run, the order is the order the two readers
/// reached the shared queue in, which ordinary task scheduling decides.
/// Concurrent runs mix with the same limit. Use `ShellOutputEvent.commandID` to
/// tell the runs apart.
///
/// **Backpressure — bytes go away, the child never waits.** See the header of
/// this file. A slow read costs bytes and not the progress of the child: after
/// `maxPendingBytes` of undelivered bytes pile up, an arriving chunk goes away
/// and one gap event reports it. The stream neither grows without bound nor
/// pushes back on the child. Thus a host that never reads at all does no harm
/// to the run — it simply sees nothing.
public final class ShellOutputChunkStream: AsyncSequence, Sendable {
    /// The type of event this stream gives out.
    public typealias Element = ShellOutputEvent

    /// The budget of pending bytes this stream takes when the caller states
    /// none: 1 MiB.
    ///
    /// The value is written as one number. Do not write it as a calculation: a
    /// calculation makes two numbers that have no name.
    ///
    /// It is large enough that a host which keeps up never sees a gap, and
    /// small enough that a host which falls behind costs an ordinary amount of
    /// memory.
    ///
    /// The budget bounds the BYTES only. An event that carries no payload — a
    /// gap and a completion marker — never goes away. Thus a stream that a host
    /// subscribes to and then walks away from — never read, never finished —
    /// also keeps up to three small events for each run, with no end. Nothing
    /// bounds that part except the number of runs, and that is why a host which
    /// stops listening must call `finish()`. A host whose reading task is
    /// CANCELLED owes nothing: the cancel ends the stream by itself — see
    /// `Iterator.next()`.
    public static let defaultMaxPendingBytes = 1_048_576

    /// The bytes that may stand delivered and unread before an arriving chunk
    /// starts to go away.
    ///
    /// The stream examines the budget BEFORE it adds the arriving chunk. Thus a
    /// chunk that is larger than the whole budget still arrives, and does not
    /// go away for ever. What the stream holds therefore peaks at
    /// `maxPendingBytes` plus the largest single chunk, less one byte. With the
    /// pipe-sized chunks of the runner that excess is small. With a very small
    /// budget it is not, and the bound above is the one to reason with.
    public let maxPendingBytes: Int

    /// Makes a stream with the budget of pending bytes it must hold.
    ///
    /// - Parameter maxPendingBytes: The bytes that may stand delivered and
    ///   unread before a chunk goes away. The default is
    ///   `defaultMaxPendingBytes`. It must be positive: a budget of zero or
    ///   less would make each chunk go away for ever, and the stream would give
    ///   nothing but gaps.
    public convenience init(maxPendingBytes: Int = ShellOutputChunkStream.defaultMaxPendingBytes) {
        self.init(maxPendingBytes: maxPendingBytes, onConsumerWait: nil)
    }

    /// Makes a stream with the budget of pending bytes it must hold, and a
    /// hook that runs each time a consumer starts to wait for an event.
    ///
    /// This is an internal hook for the tests. A test that must cancel a
    /// consumer while it waits in `Iterator.next()` needs the event that the
    /// consumer reached that wait. The hook runs in `Iterator.next()`, just
    /// before the wait on the underlying `AsyncStream`.
    ///
    /// - Parameters:
    ///   - maxPendingBytes: The bytes that may stand delivered and unread
    ///     before a chunk goes away. It must be positive.
    ///   - onConsumerWait: The hook, or `nil` for none.
    init(maxPendingBytes: Int, onConsumerWait: (@Sendable () -> Void)?) {
        precondition(maxPendingBytes > 0, "maxPendingBytes must be positive, got \(maxPendingBytes)")
        self.maxPendingBytes = maxPendingBytes
        self.onConsumerWait = onConsumerWait
        let (base, continuation) = AsyncStream<ShellOutputEvent>.makeStream()
        self.base = base
        self.continuation = continuation
    }

    /// The hook that runs each time a consumer starts to wait for an event,
    /// or `nil` for none. See ``init(maxPendingBytes:onConsumerWait:)``.
    fileprivate let onConsumerWait: (@Sendable () -> Void)?

    deinit {
        continuation.finish()
    }

    /// Tells if the stream ended, and thus gives no further event.
    ///
    /// `finish()` sets it, and so does a cancel of the task of the CONSUMER
    /// while that task reads: `AsyncStream` reads a cancel as the end of the
    /// stream, and no call gives the stream back. Thus the two are one state
    /// and not two. A host that holds a subscription reads this to tell "quiet"
    /// from "gone".
    public var isFinished: Bool { state.withLock { $0.isFinished } }

    /// Ends the stream: the `for await` loop that reads it returns, and each
    /// later `send` and `complete` does nothing.
    ///
    /// A second call does nothing more.
    public func finish() {
        state.withLock { $0.isFinished = true }
        continuation.finish()
    }

    /// The stored raw stdout and stderr of the run with `commandID`, or `nil`
    /// when this stream saw no output under that token.
    ///
    /// This is the "replace" half of the contract the header of this file
    /// states. It answers with everything that is stored for the run, up to the
    /// cap of the store (see `ShellRawOutput.truncated`) or to a failed write
    /// (see `ShellOutputSnapshot.outputLoss`), and it pays no
    /// attention to what the live view let go under backpressure. Call it at any
    /// point in the life of a run — while the child still runs, after a gap, or
    /// after the completion marker.
    ///
    /// It loads the full stored output. To read a part, use
    /// `outputInfo(for:)` and `readOutput(for:stream:from:count:)`.
    ///
    /// - Parameter commandID: The completion token of the run to read back.
    /// - Returns: The stored raw output of that run, or `nil`. `nil` has two
    ///   meanings here: a token this stream never saw, and an output whose files
    ///   do not read. The files go away with the shell store, or with the folder
    ///   of the host. ``storedSnapshot(for:)`` tells the two apart.
    public func snapshot(for commandID: String) -> ShellOutputSnapshot? {
        (try? storedSnapshot(for: commandID)) ?? nil
    }

    /// The stored raw stdout and stderr of the run with `commandID`, as
    /// ``snapshot(for:)`` gives them, but an output that does not read is an
    /// error and not `nil`.
    ///
    /// - Parameter commandID: The completion token of the run to read back.
    /// - Returns: The stored raw output of that run, or `nil` only for a token
    ///   this stream never saw.
    /// - Throws: An error with a clear text and no path when the files of the
    ///   output do not exist now or do not read.
    public func storedSnapshot(for commandID: String) throws -> ShellOutputSnapshot? {
        guard let output = followedOutput(for: commandID) else { return nil }
        let info = output.info
        func raw(_ stream: ShellOutputStream, _ counts: ShellOutputInfo.Stream) throws -> ShellRawOutput {
            ShellRawOutput(
                bytes: try output.bytes(of: stream, from: 0, count: counts.storedByteCount),
                binaryDetected: info.binaryDetected, truncated: info.truncated,
                storedByteCount: info.stdout.storedByteCount + info.stderr.storedByteCount,
                arrivedByteCount: counts.arrivedByteCount)
        }
        return ShellOutputSnapshot(
            stdout: try raw(.stdout, info.stdout), stderr: try raw(.stderr, info.stderr),
            outputLoss: info.outputLoss)
    }

    /// The byte counts and the flags of the stored output of the run with
    /// `commandID` now. It reads no output.
    ///
    /// - Parameter commandID: The completion token of the run.
    /// - Returns: The counts, or `nil` when this stream saw no output under that
    ///   token.
    public func outputInfo(for commandID: String) -> ShellOutputInfo? {
        followedOutput(for: commandID)?.info
    }

    /// Reads a part of the stored output of the run with `commandID`, with no
    /// load of the other parts.
    ///
    /// - Parameters:
    ///   - commandID: The completion token of the run.
    ///   - stream: The stream to read.
    ///   - offset: The first byte to read, as an offset in the stored bytes of
    ///     that stream.
    ///   - count: The most bytes to read.
    /// - Returns: The bytes, exactly as the child wrote them. There are fewer
    ///   than `count` bytes at the end of the stored bytes, and none after it.
    ///   `nil` when this stream saw no output under that token.
    /// - Throws: An error with a clear text when the files of the output do not
    ///   exist now or do not read.
    public func readOutput(
        for commandID: String, stream: ShellOutputStream, from offset: Int, count: Int
    ) throws -> [UInt8]? {
        try followedOutput(for: commandID)?.bytes(of: stream, from: offset, count: count)
    }

    /// The files of the run with `commandID`.
    ///
    /// - Parameter commandID: The completion token of the run.
    /// - Returns: The files, or `nil` when no output arrived under that token.
    private func followedOutput(for commandID: String) -> ShellCommandOutput? {
        guard let output = state.withLock({ $0.outputs[commandID] }) else { return nil }
        let info = output.info
        return info.stdout.arrivedByteCount + info.stderr.arrivedByteCount > 0 ? output : nil
    }

    /// Starts to read the events of this stream.
    ///
    /// - Returns: An iterator over the events, in delivery order.
    public func makeAsyncIterator() -> Iterator {
        Iterator(base: base.makeAsyncIterator(), owner: self)
    }

    /// The iterator that `makeAsyncIterator()` gives out.
    ///
    /// It holds the iterator of the underlying `AsyncStream` for one reason: to
    /// count a read against the budget of pending bytes. A read here is what
    /// makes room for the next chunk.
    public struct Iterator: AsyncIteratorProtocol {
        fileprivate var base: AsyncStream<ShellOutputEvent>.AsyncIterator
        fileprivate let owner: ShellOutputChunkStream

        /// The next event, or `nil` after the stream ended.
        ///
        /// `nil` covers the two ways the stream can end — `finish()`, and a
        /// cancel of this task while it waits here. The underlying
        /// `AsyncStream` does not tell the two apart, and it need not: after
        /// either one the stream is spent and it can give nothing more. Thus
        /// `nil` is where the stream is MARKED finished, which is what stops
        /// the producer from keeping budget for bytes that no consumer can take
        /// or release. Without that mark a cancelled consumer would hold the
        /// budget for the life of the object.
        ///
        /// - Returns: The next event in delivery order, or `nil` at the end.
        public mutating func next() async -> ShellOutputEvent? {
            owner.onConsumerWait?()
            guard let event = await base.next() else {
                owner.finish()
                return nil
            }
            owner.releaseBudget(for: event)
            return event
        }
    }

    // MARK: - The producer side

    /// Makes the stored output of a run readable from this stream. After
    /// `finish()` it does nothing.
    ///
    /// The runner calls this only after the child started, and before it reads
    /// the first chunk. This stream keeps the output for its full life, thus the
    /// output of a command that did not start would keep its files open.
    ///
    /// - Parameter output: The files of the run.
    func follow(_ output: ShellCommandOutput) {
        state.withLock { pending in
            guard !pending.isFinished else { return }
            pending.outputs[output.commandID] = output
        }
    }

    /// Offers one raw chunk to the consumer. The chunk goes away when the
    /// budget of pending bytes is spent.
    ///
    /// It never blocks and it never suspends.
    ///
    /// The chunk that goes away is the ARRIVING one, and not a chunk that is
    /// already in the queue. That is what keeps a gap honest: each event the
    /// consumer did not take yet stands BEFORE the hole, thus the gap that
    /// stands before the next accepted chunk stands exactly where the missing
    /// bytes were. A stream that dropped the oldest event instead would put the
    /// hole behind events that already stand past it, and no position of a
    /// marker could state that.
    ///
    /// - Parameters:
    ///   - commandID: The completion token of the run that wrote the bytes.
    ///   - stream: Which of the two streams of that run the bytes came from.
    ///   - bytes: The bytes, exactly as the child wrote them.
    func send(commandID: String, from stream: ShellOutputStream, bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        let key = GapKey(commandID: commandID, stream: stream)
        let events = state.withLock { pending -> [ShellOutputEvent] in
            guard !pending.isFinished else { return [] }

            guard pending.byteCount < maxPendingBytes else {
                pending.droppedBytes[key, default: 0] += bytes.count
                return []
            }
            pending.byteCount += bytes.count
            return Self.takeOwedGap(for: key, from: &pending.droppedBytes)
                + [ShellOutputEvent(commandID: commandID, kind: .output(stream: stream, bytes: bytes))]
        }
        deliver(events)
    }

    /// Delivers the completion marker of `commandID`, after any gap the two
    /// streams of that run still owe.
    ///
    /// The marker never goes away, and the call never blocks.
    ///
    /// - Parameter commandID: The completion token of the run that ended.
    func complete(commandID: String) {
        let events = state.withLock { pending -> [ShellOutputEvent] in
            guard !pending.isFinished else { return [] }
            var owed: [ShellOutputEvent] = []
            for stream in ShellOutputStream.allCases {
                owed += Self.takeOwedGap(
                    for: GapKey(commandID: commandID, stream: stream),
                    from: &pending.droppedBytes)
            }
            return owed + [ShellOutputEvent(commandID: commandID, kind: .completed)]
        }
        deliver(events)
    }

    // MARK: - Storage

    /// The key of the drop accounting: one pair of a run and a stream. A gap
    /// belongs to one stream of one run, and never to a whole run.
    private struct GapKey: Hashable, Sendable {
        /// The completion token of the run whose bytes went away.
        let commandID: String
        /// The stream they went away from.
        let stream: ShellOutputStream
    }

    /// Everything the producer and the consumer share, under one lock.
    ///
    /// How many bytes stand in the queue and unread, what went away and is not
    /// reported yet, whether the host stopped listening, and the files behind
    /// the snapshot.
    private struct PendingState: Sendable {
        /// The bytes that went into the queue and that no consumer took yet.
        var byteCount = 0

        /// The bytes that went away and that no gap reported yet, for each pair
        /// of a run and a stream.
        var droppedBytes: [GapKey: Int] = [:]

        /// Tells if `finish()` ran. Each later send does nothing.
        var isFinished = false

        /// The files of each run, which the snapshot reads. An entry holds no
        /// output in memory, and it stays for the life of this stream.
        var outputs: [String: ShellCommandOutput] = [:]
    }

    private let base: AsyncStream<ShellOutputEvent>
    private let continuation: AsyncStream<ShellOutputEvent>.Continuation
    private let state = Mutex(PendingState())

    /// Takes the gap event that `key` owes out of the drop counters.
    ///
    /// The call removes the counter it reports, thus the same bytes are never
    /// reported two times. The result is empty when nothing went away for that
    /// pair of a run and a stream since its last delivered event.
    ///
    /// - Parameters:
    ///   - key: The pair of a run and a stream to report on.
    ///   - dropped: The drop counters to take the entry out of.
    /// - Returns: The one gap event that is owed, or an empty array.
    private static func takeOwedGap(
        for key: GapKey, from dropped: inout [GapKey: Int]
    ) -> [ShellOutputEvent] {
        guard let byteCount = dropped.removeValue(forKey: key) else { return [] }
        return [
            ShellOutputEvent(
                commandID: key.commandID,
                kind: .gap(stream: key.stream, droppedByteCount: byteCount))
        ]
    }

    /// Gives `events` to the consumer, in order.
    ///
    /// The call stands outside the lock. The decision of WHAT to deliver is the
    /// part that needs the lock, and the enqueue itself does not.
    ///
    /// - Parameter events: The events to enqueue, in delivery order.
    private func deliver(_ events: [ShellOutputEvent]) {
        for event in events {
            continuation.yield(event)
        }
    }

    /// Gives the bytes of an event back to the budget, after the consumer took
    /// that event.
    ///
    /// It is the counterpart of the `send` that spent them, and it is the one
    /// thing that makes room for a new chunk.
    ///
    /// - Parameter event: The event the consumer just took.
    fileprivate func releaseBudget(for event: ShellOutputEvent) {
        guard case .output(_, let bytes) = event.kind else { return }
        state.withLock { $0.byteCount -= bytes.count }
    }
}
