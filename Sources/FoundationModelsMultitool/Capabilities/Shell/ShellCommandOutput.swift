// `ShellCommandOutput` — the files that hold the output of one shell command.
//
// A command has three files:
//
//   - `stdout` and `stderr` hold the raw bytes that the child wrote.
//   - The index of the lines has one record of 16 bytes for each line: the
//     stream of the line, its offset in the file of that stream, and its
//     length. The records have the order of arrival, thus the number of a line
//     is the position of its record. A reader gets line N with one read of the
//     index and one read of the bytes, and it loads nothing else.
//
// WHAT MAKES THE FILES: `ShellState.startCommand` makes them before the child
// starts. `ToolOutputFile` of FoundationModelsExtras owns the rules of a file:
// a new name, mode 0600, and a folder with mode 0700.
//
// WHERE THEY ARE: in a folder that only one `ShellState` uses. Its name has the
// process, the start time of the process and the session UUID of the state. It
// is in the folder of the call (`ToolContext.toolOutputFolder`) when the host
// gives one, and in `<store>/output/` in each other case. One command keeps the
// folder that its start used.
//
// WHAT REMOVES THEM: the owner of the place.
//
//   - The host owns the folder of a call and the store directory that it gives.
//     This package removes no output there, also not at the end of a state and
//     not after a crash. A session of the host can need the output later.
//   - This package owns the default store directory, `.shell` in the temporary
//     folder. `ShellState` removes its folder there at its end. After a crash,
//     the next `ShellStore` on the default directory removes each folder whose
//     process is not alive. See `ShellOutputFolder`.
//
// The file `log` in a store directory is from an earlier version of this
// package. Nothing reads it now, and no code removes it.
//
// A reader can read while the child writes. It takes the counts first, and it
// reads only what the counts cover. After `finish()` the counts do not change,
// thus they are the length of the output of an ended command.

import Foundation
import FoundationModelsExtras
import Synchronization

/// The files with the output of one command: one writer, and any number of
/// readers.
final class ShellCommandOutput: Sendable {

    /// The byte that ends a line.
    static let newlineByte = UInt8(ascii: "\n")

    /// The byte before the line end of a CRLF line.
    private static let carriageReturnByte = UInt8(ascii: "\r")

    /// The line that a truncated capture gets at its end.
    private static let truncationMarker = "[Output truncated - exceeded size limit]"

    /// The start of each file name.
    private static let fileLabel = "shell"

    /// The extension of the files that hold raw bytes.
    private static let bytesExtension = "log"

    /// The extension of the index of the lines.
    private static let linesExtension = "lines"

    /// The completion token of the command.
    let commandID: String

    /// The folder of the files.
    let folder: URL

    /// The place of each file.
    private let urls: [OutputFile: URL]

    /// What the writer and the readers share.
    private let state: Mutex<State>

    /// Makes the three files in `folder`, and the folder when it does not
    /// exist.
    ///
    /// - Parameters:
    ///   - commandID: The completion token of the command.
    ///   - folder: The folder of the files.
    ///   - maxSize: The cap on the stored bytes of the two streams together.
    /// - Throws: ``ShellStateError/outputNotMade(reason:)`` when the folder or a
    ///   file cannot be made.
    init(commandID: String, in folder: URL, maxSize: Int) throws {
        func create(_ file: OutputFile) throws -> ToolOutputFile {
            let pathExtension = file == .index ? Self.linesExtension : Self.bytesExtension
            do {
                return try ToolOutputFile.create(in: folder, named: Self.fileLabel, pathExtension: pathExtension)
            } catch {
                Self.log(error, of: commandID, at: file, doing: .make)
                throw ShellStateError.outputNotMade(reason: ShellOutputLoss.systemReason(of: error))
            }
        }
        let stdout = try create(.stdout)
        let stderr = try create(.stderr)
        let lines = try create(.index)
        self.commandID = commandID
        self.folder = folder
        self.urls = [.stdout: stdout.url, .stderr: stderr.url, .index: lines.url]
        self.state = Mutex(
            State(
                cap: OutputCap(maxSize: maxSize),
                handles: Handles(
                    streams: StreamPair(stdout: stdout.handle, stderr: stderr.handle), lines: lines.handle)))
    }

    // MARK: - Writing

    /// Writes one chunk of one stream, and the records of the lines that it
    /// completes.
    ///
    /// A binary capture gets no record after its first null byte, because it
    /// has no lines that a person can read. ``finish()`` gives it one line. The
    /// lines before the null byte get their records, also when they are in the
    /// same chunk.
    ///
    /// After a failed write, the output only counts the bytes that arrive.
    ///
    /// - Parameters:
    ///   - bytes: The bytes, exactly as the child wrote them.
    ///   - stream: The stream that they came from.
    /// - Throws: The error of the write, one time. The output is then at its
    ///   end: the stored lines stay readable, and ``loss`` tells what is
    ///   missing.
    func append(_ bytes: [UInt8], from stream: ShellOutputStream) throws {
        let isWritable = state.withLock { state in
            state.streams[stream].arrived += bytes.count
            return state.failure == nil
        }
        guard isWritable else { return }
        try write { state, handles throws(WriteError) in
            let wasBinary = state.cap.binaryDetected
            let admitted = bytes.prefix(state.cap.admit(bytes))
            guard !admitted.isEmpty else { return [] }
            try handles.write(Data(admitted), to: OutputFile(stream))

            let start = state.streams[stream].stored
            state.streams[stream].stored += admitted.count
            guard !wasBinary else { return [] }
            var records: [LineRecord] = []
            let text = admitted.prefix { $0 != OutputCap.nullByte }
            for (index, byte) in text.enumerated() where byte == Self.newlineByte {
                records.append(state.endLine(of: stream, at: start + index))
            }
            return records
        }
    }

    /// Writes the last records, and closes the files for writing: the last line
    /// of each stream when it has no line end, and the line that tells of a cut
    /// or of binary content. A second call does nothing.
    ///
    /// - Throws: The error of the write, as ``append(_:from:)`` does.
    func finish() throws {
        guard state.withLock({ $0.handles != nil }) else { return }
        try write { state, _ in
            if state.cap.binaryDetected {
                return [LineRecord(kind: .binary, offset: 0, length: state.cap.storedByteCount)]
            }
            var records: [LineRecord] = []
            for stream in ShellOutputStream.allCases
            where state.streams[stream].stored > state.streams[stream].lineStart {
                records.append(state.endLine(of: stream, at: state.streams[stream].stored))
            }
            if state.cap.truncated {
                records.append(LineRecord(kind: .truncated, offset: 0, length: 0))
            }
            return records
        }
        state.withLock { $0.handles = nil }
    }

    /// Runs one step of the writer, and writes the records that it gives.
    ///
    /// The count of the lines grows after the write of the records, thus a
    /// reader never reads a record that is not in the file. An error ends the
    /// output, because the length of the files is not known after it.
    ///
    /// - Parameter step: The step. It gives the records of the new lines.
    /// - Throws: The error of a write, or `EBADF` when the output is at its
    ///   end.
    private func write(_ step: (inout State, Handles) throws(WriteError) -> [LineRecord]) throws {
        do throws(WriteError) {
            try state.withLock { state throws(WriteError) in
                guard let handles = state.handles else { throw WriteError(file: .index, cause: POSIXError(.EBADF)) }
                let before = state.streams
                do throws(WriteError) {
                    let records = try step(&state, handles)
                    guard !records.isEmpty else { return }
                    try handles.write(Data(records.flatMap(\.bytes)), to: .index)
                    state.lineCount += records.count
                } catch {
                    // The index does not have the lines of this step, thus they
                    // are a part of the loss.
                    for stream in ShellOutputStream.allCases {
                        state.streams[stream].lineStart = before[stream].lineStart
                    }
                    state.handles = nil
                    state.failure = Failure(reason: ShellOutputLoss.systemReason(of: error.cause))
                    throw error
                }
            }
        } catch {
            Self.log(error.cause, of: commandID, at: error.file, doing: .write)
            throw error.cause
        }
    }

    /// Keeps the fact whether the runner stopped the command because of the
    /// failed write. It does nothing when no write failed.
    ///
    /// - Parameter stopped: `true` when this was the cause of the end.
    func setStoppedByLoss(_ stopped: Bool) {
        state.withLock { $0.failure?.stoppedCommand = stopped }
    }

    /// Writes the failure of a file operation to the log, with no path. The log
    /// leaves the process, and a path has the name of the user.
    ///
    /// - Parameters:
    ///   - error: The error of the system.
    ///   - commandID: The completion token of the command.
    ///   - file: The file that the operation was for.
    ///   - action: The operation.
    private static func log(
        _ error: any Error, of commandID: String, at file: OutputFile, doing action: FileAction
    ) {
        var metadata = MultitoolTelemetry.errorMetadata(of: error)
        metadata[MultitoolTelemetry.AttributeKey.completionToken.rawValue] = "\(commandID)"
        metadata[MultitoolTelemetry.LogMetadataKey.shellOutputFile.rawValue] = "\(file.rawValue)"
        metadata[MultitoolTelemetry.LogMetadataKey.shellOutputAction.rawValue] = "\(action.rawValue)"
        if let code = ShellOutputLoss.posixCode(of: error as NSError) {
            metadata[MultitoolTelemetry.LogMetadataKey.posixCode.rawValue] = "\(code)"
        }
        MultitoolTelemetry.logger.log(.shellOutputFileFailed, level: .error, metadata: metadata)
    }

    /// Makes each later write fail, as a full disk does.
    ///
    /// This is an internal hook for the tests. It puts a file that is open only
    /// for reading in place of one file, thus the system refuses the next write
    /// with `EBADF`.
    ///
    /// - Parameter isIndex: `true` for the index of the lines, and `false` for
    ///   the file of the standard output.
    /// - Throws: `POSIXError` when the hook does not work.
    func failWrites(ofIndex isIndex: Bool = false) throws {
        try state.withLock { state in
            guard let handle = isIndex ? state.handles?.lines : state.handles?.streams.stdout else { return }
            let readOnly = try FileHandle(forReadingFrom: URL(filePath: "/dev/null"))
            guard dup2(readOnly.fileDescriptor, handle.fileDescriptor) >= 0 else { throw POSIXError(.EBADF) }
        }
    }

    // MARK: - Reading the state

    /// The count of the lines that a reader can read now.
    var lineCount: Int { state.withLock { $0.lineCount } }

    /// The part of the output that is not in the stored lines, or `nil` when
    /// each line is there. Each reader of the output must tell it. See
    /// `ShellOutputLoss`.
    var loss: ShellOutputLoss? { state.withLock { $0.loss } }

    /// Tells if a write failed. A size limit or binary content is also a
    /// ``loss``, but it is not a failure.
    var hasFailedWrite: Bool { state.withLock { $0.failure != nil } }

    /// The byte counts and the flags of the output now.
    var info: ShellOutputInfo {
        state.withLock { state in
            func info(of stream: ShellOutputStream) -> ShellOutputInfo.Stream {
                ShellOutputInfo.Stream(
                    storedByteCount: state.streams[stream].stored,
                    arrivedByteCount: state.streams[stream].arrived)
            }
            let loss = state.loss
            return ShellOutputInfo(
                stdout: info(of: .stdout), stderr: info(of: .stderr),
                binaryDetected: state.cap.binaryDetected,
                truncated: state.cap.truncated || state.failure != nil && (loss?.unstoredByteCount ?? 0) > 0,
                outputLoss: loss)
        }
    }

    // MARK: - Reading the files

    /// Gives the lines of a range to `body`, one at a time.
    ///
    /// Only the records and the bytes of the range are read, and only one line
    /// is in memory. Each line decodes as UTF-8 with replacement, and one `\r`
    /// at its end goes away.
    ///
    /// - Parameters:
    ///   - first: The number of the first line, from 1.
    ///   - last: The number of the last line, or `nil` for the last line that
    ///     is there.
    ///   - body: What gets each line.
    /// - Throws: ``ShellStateError/outputGone(_:)`` when the files do not exist
    ///   now, ``ShellStateError/outputUnreadable(_:reason:)`` when they do not
    ///   read, or what `body` throws.
    func forEachLine(from first: Int = 1, to last: Int? = nil, _ body: (LogLine) throws -> Void) throws {
        let count = lineCount
        let lower = max(1, first)
        let upper = min(count, last ?? count)
        guard lower <= upper else { return }

        let index = try reader(of: .index)
        let streams = StreamPair(
            stdout: try reader(of: .stdout), stderr: try reader(of: .stderr))
        for number in lower...upper {
            let line = try reading(.index) {
                let record = try LineRecord(
                    bytes: index.read(count: LineRecord.byteCount, at: (number - 1) * LineRecord.byteCount))
                return LogLine(lineNumber: number, text: try text(of: record, in: streams))
            }
            try body(line)
        }
    }

    /// Reads the lines of a range.
    ///
    /// - Parameters:
    ///   - first: The number of the first line, from 1.
    ///   - last: The number of the last line, or `nil` for the last line that
    ///     is there.
    /// - Returns: The lines, in order.
    /// - Throws: What ``forEachLine(from:to:_:)`` throws.
    func lines(from first: Int = 1, to last: Int? = nil) throws -> [LogLine] {
        var lines: [LogLine] = []
        try forEachLine(from: first, to: last) { lines.append($0) }
        return lines
    }

    /// Reads a part of the stored bytes of one stream.
    ///
    /// - Parameters:
    ///   - stream: The stream to read.
    ///   - offset: The first byte to read, as an offset in the stored bytes.
    ///   - count: The most bytes to read.
    /// - Returns: The bytes. There are fewer than `count` bytes at the end of
    ///   the stored bytes, and none after it.
    /// - Throws: ``ShellStateError/outputGone(_:)`` when the files do not exist
    ///   now, or ``ShellStateError/outputUnreadable(_:reason:)`` when they do not
    ///   read.
    func bytes(of stream: ShellOutputStream, from offset: Int, count: Int) throws -> [UInt8] {
        let stored = state.withLock { $0.streams[stream].stored }
        guard offset >= 0, offset < stored, count > 0 else { return [] }
        let file = try reader(of: OutputFile(stream))
        return try reading(OutputFile(stream)) { try file.read(count: min(count, stored - offset), at: offset) }
    }

    /// The text of one line.
    ///
    /// - Parameters:
    ///   - record: The record of the line.
    ///   - streams: The open files of the two streams.
    /// - Returns: The text.
    /// - Throws: The error of the read.
    private func text(of record: LineRecord, in streams: StreamPair<FileReader>) throws -> String {
        let file: FileReader
        switch record.kind {
        case .stdout: file = streams.stdout
        case .stderr: file = streams.stderr
        case .binary: return "[Binary content: \(record.length) bytes]"
        case .truncated: return Self.truncationMarker
        }
        var bytes = try file.read(count: record.length, at: record.offset)
        if bytes.last == Self.carriageReturnByte { bytes.removeLast() }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Opens one file of this output for reading.
    ///
    /// - Parameter file: The file.
    /// - Returns: The open file.
    /// - Throws: ``ShellStateError/outputGone(_:)`` when the file does not
    ///   exist, or ``ShellStateError/outputUnreadable(_:reason:)``.
    private func reader(of file: OutputFile) throws -> FileReader {
        try reading(file) {
            guard let url = urls[file] else { throw POSIXError(.ENOENT) }
            return try FileReader(url)
        }
    }

    /// Does one read, and gives its failure as an error with no path.
    ///
    /// - Parameters:
    ///   - file: The file of the read, for the log. A line is the index and the
    ///     bytes together, and the log names the index.
    ///   - read: The read.
    /// - Returns: What `read` gives.
    /// - Throws: ``ShellStateError/outputGone(_:)`` when the file does not
    ///   exist, or ``ShellStateError/outputUnreadable(_:reason:)``.
    private func reading<Value>(_ file: OutputFile, _ read: () throws -> Value) throws -> Value {
        do {
            return try read()
        } catch let error as POSIXError where error.code == .ENOENT {
            throw ShellStateError.outputGone(commandID)
        } catch {
            Self.log(error, of: commandID, at: file, doing: .read)
            throw ShellStateError.outputUnreadable(commandID, reason: ShellOutputLoss.systemReason(of: error))
        }
    }
}

// MARK: - The parts

extension ShellCommandOutput {

    /// One of the three files of a command, as the log names it.
    private enum OutputFile: String {
        /// The bytes of the standard output.
        case stdout
        /// The bytes of the standard error.
        case stderr
        /// The index of the lines.
        case index

        /// The file with the bytes of `stream`.
        init(_ stream: ShellOutputStream) {
            switch stream {
            case .stdout: self = .stdout
            case .stderr: self = .stderr
            }
        }
    }

    /// An operation on a file, as the log names it.
    private enum FileAction: String {
        /// The file or its folder is made.
        case make
        /// Bytes go into the file.
        case write
        /// The file is opened or read.
        case read
    }

    /// The error of a write, with the file that did not take the bytes.
    private struct WriteError: Error {
        /// The file.
        let file: OutputFile
        /// The error of the system.
        let cause: any Error
    }

    /// One value for each of the two streams.
    private struct StreamPair<Value: Sendable>: Sendable {
        /// The value of the standard output.
        var stdout: Value
        /// The value of the standard error.
        var stderr: Value

        /// The value of `stream`.
        subscript(stream: ShellOutputStream) -> Value {
            get {
                switch stream {
                case .stdout: stdout
                case .stderr: stderr
                }
            }
            set {
                switch stream {
                case .stdout: stdout = newValue
                case .stderr: stderr = newValue
                }
            }
        }
    }

    /// The counts of one stream.
    private struct StreamCounts {
        /// The bytes of this stream in its file.
        var stored = 0
        /// The bytes that arrived, the bytes past the cap included.
        var arrived = 0
        /// The offset of the line that has no record yet.
        var lineStart = 0
    }

    /// A write that failed.
    private struct Failure {
        /// The reason of the system, with no path.
        let reason: String
        /// Tells if the runner stopped the command because of this.
        var stoppedCommand = false
    }

    /// The files that are open for writing.
    private struct Handles {
        /// The file of each stream.
        let streams: StreamPair<FileHandle>
        /// The index of the lines.
        let lines: FileHandle

        /// Writes bytes to the end of a file.
        ///
        /// - Parameters:
        ///   - data: The bytes.
        ///   - file: The file.
        /// - Throws: ``WriteError`` when the system refuses the write.
        func write(_ data: Data, to file: OutputFile) throws(WriteError) {
            let handle =
                switch file {
                case .stdout: streams.stdout
                case .stderr: streams.stderr
                case .index: lines
                }
            do {
                try handle.write(contentsOf: data)
            } catch {
                throw WriteError(file: file, cause: error)
            }
        }
    }

    /// What the writer and the readers share.
    private struct State {
        /// The rules of the capture.
        var cap: OutputCap
        /// The files, or `nil` when the output is at its end.
        var handles: Handles?
        /// The counts of each stream.
        var streams = StreamPair(stdout: StreamCounts(), stderr: StreamCounts())
        /// The count of the records in the index.
        var lineCount = 0
        /// The write that ended the output, or `nil`.
        var failure: Failure?

        /// The part that is not in the stored lines, or `nil`.
        var loss: ShellOutputLoss? {
            let cause: ShellOutputLoss.Cause
            if let failure {
                cause = .failedWrite(reason: failure.reason, stoppedCommand: failure.stoppedCommand)
            } else if cap.truncated {
                cause = .sizeLimit(byteCount: cap.maxSize)
            } else if cap.binaryDetected {
                cause = .binaryContent
            } else {
                return nil
            }
            // A failed write and a null byte end the records, thus the bytes
            // from the last record are missing. A cut alone does not.
            let recordsEnded = failure != nil || cap.binaryDetected
            let counts = [streams.stdout, streams.stderr]
            let unstored = counts.reduce(0) { $0 + $1.arrived - $1.stored }
            return ShellOutputLoss(
                cause: cause,
                missingByteCount: recordsEnded ? counts.reduce(0) { $0 + $1.arrived - $1.lineStart } : unstored,
                unstoredByteCount: unstored)
        }

        /// Ends the line of `stream` that is open now.
        ///
        /// - Parameters:
        ///   - stream: The stream of the line.
        ///   - end: The offset after the last byte of the line.
        /// - Returns: The record of the line.
        mutating func endLine(of stream: ShellOutputStream, at end: Int) -> LineRecord {
            let start = streams[stream].lineStart
            streams[stream].lineStart = end + 1
            return LineRecord(kind: stream == .stdout ? .stdout : .stderr, offset: start, length: end - start)
        }
    }

    /// One record of the index: two little-endian 64-bit words. The first word
    /// is the offset. The second word has the kind in its highest byte and the
    /// length in the other bytes.
    private struct LineRecord {
        /// What the line is.
        enum Kind: UInt64 {
            /// Bytes of the standard output.
            case stdout
            /// Bytes of the standard error.
            case stderr
            /// The line in place of binary content. The length is the count of
            /// the stored bytes.
            case binary
            /// The line that tells of a cut.
            case truncated
        }

        /// The size of one word.
        private static let wordByteCount = MemoryLayout<UInt64>.size
        /// The count of the words of one record: the offset, and the kind with
        /// the length.
        private static let wordCount = 2
        /// The size of one record.
        static let byteCount = wordCount * wordByteCount
        /// The position of the kind in the second word.
        private static let kindShift = UInt64(UInt64.bitWidth - UInt8.bitWidth)

        /// What the line is.
        let kind: Kind
        /// The offset of the line in the file of its stream.
        let offset: Int
        /// The length of the line in bytes, with no line end.
        let length: Int

        /// Makes a record.
        init(kind: Kind, offset: Int, length: Int) {
            self.kind = kind
            self.offset = offset
            self.length = length
        }

        /// Decodes a record.
        ///
        /// - Parameter bytes: The ``byteCount`` bytes of the record.
        /// - Throws: `EILSEQ` when the bytes are not a record.
        init(bytes: [UInt8]) throws {
            func word(at index: Int) -> UInt64 {
                bytes.withUnsafeBytes {
                    UInt64(
                        littleEndian: $0.loadUnaligned(
                            fromByteOffset: index * Self.wordByteCount, as: UInt64.self))
                }
            }
            let second = word(at: 1)
            guard let kind = Kind(rawValue: second >> Self.kindShift), let offset = Int(exactly: word(at: 0)) else {
                throw POSIXError(.EILSEQ)
            }
            self.init(kind: kind, offset: offset, length: Int(second & ((1 << Self.kindShift) - 1)))
        }

        /// The encoded record.
        var bytes: [UInt8] {
            [UInt64(offset), kind.rawValue << Self.kindShift | UInt64(length)]
                .flatMap { word in withUnsafeBytes(of: word.littleEndian) { Array($0) } }
        }
    }

    /// One file that is open for reading. It closes with the last reference.
    private final class FileReader: Sendable {
        private let descriptor: Int32

        /// Opens a file.
        ///
        /// - Parameter url: The file.
        /// - Throws: `POSIXError` when the file does not open.
        init(_ url: URL) throws {
            let opened = open(url.path, O_RDONLY | O_CLOEXEC)
            guard opened >= 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            descriptor = opened
        }

        deinit {
            close(descriptor)
        }

        /// Reads an exact count of bytes.
        ///
        /// - Parameters:
        ///   - count: The count of bytes.
        ///   - offset: The offset of the first byte.
        /// - Returns: The bytes.
        /// - Throws: `POSIXError` when the read fails, or when the file is
        ///   shorter than its counts.
        func read(count: Int, at offset: Int) throws -> [UInt8] {
            try [UInt8](unsafeUninitializedCapacity: count) { buffer, filled in
                while filled < count {
                    let rest = UnsafeMutableBufferPointer(rebasing: buffer[filled..<count])
                    let got = pread(descriptor, rest.baseAddress, rest.count, off_t(offset + filled))
                    if got < 0, errno == EINTR { continue }
                    guard got > 0 else {
                        throw POSIXError(got < 0 ? POSIXErrorCode(rawValue: errno) ?? .EIO : .EIO)
                    }
                    filled += got
                }
            }
        }
    }
}
