// `InnerCallCheck` — the check of the host before each call inside a
// `runCode` snippet (the rule gate of ACPAgent, card ^drzap7y).
//
// A call inside a snippet runs from a callback of the interpreter, outside the
// task tree of the tool call of the model, so the host sees only the text of
// the whole snippet. This hook gives the host each call before it runs: its
// path, its op, its arguments as JSON, and the operation that it runs
// (``OperationDescriptor``), when the tool tells it. The hand-off is plain:
// the whole call and its document text, one time, and no declared facts. A
// `graphql` call comes as one call, as any other tool call: one event for a
// rule. The check reads the arguments as the tool runs with them.
// The host gives the check with `MultiTool.Builder.withInnerCallCheck(_:)`.
// With no check, each call runs as before.
//
// Each binding of a snippet passes the check: a tool checks the arguments that
// it runs with, in `ToolInvoker.invokeNoting`, after the merge of positional
// values, the renames and the joins, and just before the call. The sandbox
// globals that read or change something pass it too (`SandboxGlobalGate`).
// Only `help()`, `docs()` and `console` do not: they read the catalog of the
// tools and write the console of the run.
// `tools.runCode` runs nothing in a snippet (the decision of the user,
// 2026-12-07: no nesting), so no check sees it. `InnerCallCheckTests` calls
// each path of a registry, so a new capability cannot go round the check.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Logging

/// One call inside a `runCode` snippet, before it runs.
public struct InnerCall: Sendable, Equatable {
    /// The path of the call in the snippet, for example `shell.run` or
    /// `files.trash`. The call of a sandbox global has the name of the global,
    /// for example `notify`.
    public let path: String

    /// The op of the call: `"verb noun"` for a verb registered under a noun,
    /// else the name of the tool.
    public let op: String

    /// The arguments of the call as JSON: the object that the tool runs with,
    /// after the merge of positional values, the renames of other names (for
    /// example `cmd` is `command`) and the joins. A `graphql` call has its
    /// whole document text here, one time.
    public let argumentsJSON: String

    /// The operation that the call runs, as `OperationLookup` of Extras gives
    /// it for the tool of the call: the operation of a verb
    /// (`tools.files.edit` is `edit file`), the operation that an operation
    /// tool resolves for the arguments, or `nil` when the tool is neither or
    /// the tool refuses the arguments.
    ///
    /// A check that classifies the call compares the `opString` of this value
    /// (the declared name), not ``op``: ``op`` is the op of the binding,
    /// `"<verb> <noun>"` (`edit files`), which is not the declared name of an
    /// operation.
    public let operation: OperationDescriptor?

    /// Makes a call.
    ///
    /// - Parameters:
    ///   - path: The path of the call in the snippet.
    ///   - op: The op of the call.
    ///   - argumentsJSON: The arguments of the call as JSON.
    ///   - operation: The operation that the call runs, or `nil`. The default is `nil`.
    public init(path: String, op: String, argumentsJSON: String, operation: OperationDescriptor? = nil) {
        self.path = path
        self.op = op
        self.argumentsJSON = argumentsJSON
        self.operation = operation
    }
}

/// The answer of the check of the host for one call.
public enum InnerCallVerdict: Sendable, Equatable {
    /// The call runs.
    case allow

    /// The call does not run. The snippet gets an error with the code and the
    /// message, for example `RULE_DENIED` and the ids of the rules.
    case deny(code: String, message: String)
}

/// The check of the host before each call inside a `runCode` snippet. It runs
/// in the task of the call; a cancel of the run cancels it.
public typealias InnerCallCheck = @Sendable (InnerCall) async -> InnerCallVerdict

/// The error that a snippet gets for a call that the check of the host
/// denied. The call did not run.
public struct InnerCallDenied: Error, Equatable, CustomStringConvertible, LocalizedError {
    /// The code of the denial.
    public let code: String

    /// The message of the denial.
    public let message: String

    /// The text that the snippet reads: the code, the message, and that a
    /// retry gives the same result, so that a model does not call it again in
    /// a `catch`.
    public var description: String {
        "\(code): \(message) The call did not run. A retry of the same call gives the same result: do not call it "
            + "again; change the work, or tell the user."
    }

    /// The same text as ``description``, for a host that reads a
    /// `LocalizedError`.
    public var errorDescription: String? { description }
}

/// The check of the host for the calls of one binding of a snippet.
struct InnerCallGate: Sendable {
    /// The check of the host.
    let check: InnerCallCheck

    /// The path and the op of the binding.
    let callName: InnerCallName

    /// The logger of the run.
    let logger: Logging.Logger

    /// Asks the check about one call of a tool, with the operation of the tool. The call runs only when the check
    /// allows it and the run is not cancelled.
    ///
    /// - Parameters:
    ///   - tool: The tool of the call, for its operation.
    ///   - arguments: The arguments of the call, from which an operation tool
    ///     resolves its operation.
    ///   - argumentsJSON: The arguments of the call as JSON.
    /// - Throws: ``InnerCallDenied`` for a denied call, and `CancellationError`
    ///   when the run was cancelled during the check.
    func pass(_ tool: any Tool, arguments: GeneratedContent, argumentsJSON: String) async throws {
        try await pass(operation: OperationLookup.operation(of: tool, arguments: arguments), argumentsJSON: argumentsJSON)
    }

    /// Asks the check about one call with a known operation. The call runs
    /// only when the check allows it and the run is not cancelled.
    ///
    /// - Parameters:
    ///   - operation: The operation that the call runs, or `nil`.
    ///   - argumentsJSON: The arguments of the call as JSON.
    /// - Throws: ``InnerCallDenied`` for a denied call, and `CancellationError`
    ///   when the run was cancelled during the check.
    func pass(operation: OperationDescriptor?, argumentsJSON: String) async throws {
        let call = InnerCall(
            path: callName.path, op: callName.op, argumentsJSON: argumentsJSON, operation: operation)
        try await ask(call)
    }

    /// Asks the check about one call.
    ///
    /// - Parameter call: The call.
    /// - Throws: ``InnerCallDenied`` for a denied call, and `CancellationError`
    ///   when the run was cancelled during the check.
    func ask(_ call: InnerCall) async throws {
        if case .deny(let code, let message) = await check(call) {
            logger.log(
                .toolInvocationDenied, level: .notice,
                metadata: MultitoolTelemetry.toolNameMetadata(callName.tool)
                    .merging([MultitoolTelemetry.LogMetadataKey.errorCode.rawValue: "\(code)"]) { $1 })
            throw InnerCallDenied(code: code, message: message)
        }
        // A cancel that comes while the host asks the user ends the call before the tool starts.
        try Task.checkCancellation()
    }
}
