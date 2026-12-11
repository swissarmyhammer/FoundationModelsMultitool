// The reads of the content that one call gives, besides the call itself (card
// ^rcafsch).
//
// A deny rule is about a read, for example `read message`. A call of another
// operation can give the same content: `read session` gives the messages of a
// transcript. The check of the host gets one operation for each call, so the
// tool tells which other reads the call runs, and the check gets each of them
// too (`InnerCallGate.passContentReads(of:operation:argumentsJSON:caller:)`).
// The content decides, not the door.
//
// A rule can be limited to one item, so the tool also tells which item each
// check is about.

import FoundationModels
import FoundationModelsExtras
import ULID

/// One read of content that a call runs, besides its own operation.
struct ContentRead: Sendable {
    /// The operation of the read.
    let operation: OperationDescriptor

    /// What the read does. A read of content can do less than its operation:
    /// the unread count of `show session` marks no message read, as `read
    /// inbox` does.
    let facts: [OperationFact]

    /// The arguments of the read as JSON, in the names of the parameters of
    /// ``operation``.
    let argumentsJSON: String
}

/// A tool with operations whose calls give content that other operations
/// read too.
protocol ContentReadingTool: OperationDescribing {
    /// The other reads that a call of one operation runs.
    ///
    /// - Parameters:
    ///   - operation: The operation of the call.
    ///   - argumentsJSON: The arguments of the call as JSON, with the names of
    ///     the parameters of `operation`.
    ///   - caller: The caller session, or `nil` for a call with none.
    /// - Returns: The reads, or none for a call that gives no content of
    ///   another read.
    func contentReads(of operation: OperationDescriptor, argumentsJSON: String, caller: ULID?) -> [ContentRead]

    /// The arguments that the check of a call gets: the arguments of the call,
    /// with each item that they name proved.
    ///
    /// - Parameters:
    ///   - operation: The operation of the call.
    ///   - argumentsJSON: The arguments of the call as JSON, with the names of
    ///     the parameters of `operation`.
    ///   - caller: The caller session, or `nil` for a call with none.
    /// - Returns: The arguments.
    func checkedArgumentsJSON(of operation: OperationDescriptor, argumentsJSON: String, caller: ULID?) -> String
}

/// Finds the tool that tells the reads of a call.
enum ContentReads {
    /// The first ``ContentReadingTool`` of a tool: the tool itself, the parent
    /// of a verb of an operation tool (``OperationVerbTool``), or a tool below
    /// a `ToolDecorator`.
    ///
    /// - Parameter tool: The tool of a call.
    /// - Returns: The tool, or `nil` when no call of `tool` gives the content
    ///   of another read.
    static func tool(in tool: Any) -> (any ContentReadingTool)? {
        if let reader = tool as? any ContentReadingTool {
            return reader
        }
        let inner: Any? = (tool as? OperationVerbTool)?.parent ?? (tool as? any ToolDecorator)?.wrapped
        return inner.flatMap { Self.tool(in: $0) }
    }
}
