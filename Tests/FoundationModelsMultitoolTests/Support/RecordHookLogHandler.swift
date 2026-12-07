// `RecordHookLogHandler` — a log handler that calls a test for each record.
//
// `MCPServer` writes a record at fixed points of a connect. Thus a record is
// an event that a test can use in place of a sleep or a poll: the test opens
// a gate, or makes another event occur, at that point.

import Logging

/// A `LogHandler` that gives the message of each record to a closure, and
/// writes nothing.
struct RecordHookLogHandler: LogHandler {
    /// What the handler calls with the message of each record, on the task
    /// that writes the record.
    let onRecord: @Sendable (String) -> Void

    /// The metadata of the handler. The handler does not read it.
    var metadata: Logger.Metadata = [:]

    /// The lowest level that the handler gets: each level, so that no record
    /// is filtered out.
    var logLevel: Logger.Level = .trace

    /// Makes a logger over a handler that calls `onRecord`.
    ///
    /// - Parameters:
    ///   - label: The label of the logger.
    ///   - onRecord: What the handler calls with the message of each record.
    /// - Returns: The logger.
    static func makeLogger(label: String, onRecord: @escaping @Sendable (String) -> Void) -> Logger {
        Logger(label: label) { _ in RecordHookLogHandler(onRecord: onRecord) }
    }

    /// Reads or writes one value of ``metadata``.
    ///
    /// - Parameter key: The key of the value.
    subscript(metadataKey key: String) -> Logger.Metadata.Value? {
        get { metadata[key] }
        set { metadata[key] = newValue }
    }

    /// Gives the message of `event` to ``onRecord``.
    ///
    /// - Parameter event: The record.
    func log(event: LogEvent) {
        onRecord(event.message.description)
    }
}
