// `InnerCallCheck` — the check of the host before each call inside a
// `runCode` snippet (the rule gate of ACPAgent, card ^drzap7y).
//
// A call inside a snippet runs from a callback of the interpreter, outside the
// task tree of the tool call of the model, so the host sees only the text of
// the whole snippet. This hook gives the host each call before it runs: its
// path, its op, its arguments as JSON, what it does (``OperationFact``), and
// the operation that it runs (``OperationDescriptor``), when the tool tells it.
// The hand-off is plain: the whole call and its document text, one time. A
// `graphql` call comes as one call, with every fact, as any other tool call.
// The check reads the arguments as the tool runs with them.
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

    /// `true` when the call changes nothing that the user, another session or
    /// a later call can see: its ``facts`` are not empty and hold only `read`
    /// and `network`, as Extras counts a read. A host that must stop each
    /// network call reads ``facts``, not this value.
    public let isReadOnly: Bool

    /// `true` when the call is unresolved: it has each fact of
    /// `OperationFact`, because what it does is not known (a tool of an MCP
    /// server, a tool of no known kind, a GraphQL document, an operation that
    /// changes something and declares no facts) or because it can do each
    /// thing (a shell command).
    ///
    /// A host whose rules have a fact that `OperationFact` does not have
    /// gives that fact to such a call too. With FoundationModelsRules, the
    /// host gives `RuleWork.unknownFacts`, which has `first-read`, in place of
    /// ``facts``. Without this, a rule about `first-read` does not see the
    /// call.
    public let isUnresolved: Bool

    /// What the call does, for the deny rules. A call whose facts are not
    /// known has each fact (`OperationFact.allCases`), so that each deny rule
    /// sees it: the rule gate fails closed for an unresolved operation. See
    /// ``isUnresolved``.
    public let facts: [OperationFact]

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
    ///   - facts: What the call does.
    ///   - operation: The operation that the call runs, or `nil`. The default is `nil`.
    public init(
        path: String, op: String, argumentsJSON: String, facts: [OperationFact], operation: OperationDescriptor? = nil
    ) {
        self.path = path
        self.op = op
        self.argumentsJSON = argumentsJSON
        self.facts = facts
        self.operation = operation
        isReadOnly = !facts.isEmpty && facts.allSatisfy(InnerCallFacts.readOnlyFacts.contains)
        isUnresolved = Set(facts).isSuperset(of: InnerCallFacts.unknown)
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

    /// Asks the check about one call of a tool, with the facts and the operation of the tool. The call runs only when
    /// the check allows it and the run is not cancelled.
    ///
    /// - Parameters:
    ///   - tool: The tool of the call, for its facts and its operation.
    ///   - arguments: The arguments of the call, from which an operation tool
    ///     resolves its operation.
    ///   - argumentsJSON: The arguments of the call as JSON.
    /// - Throws: ``InnerCallDenied`` for a denied call, and `CancellationError`
    ///   when the run was cancelled during the check.
    func pass(_ tool: any Tool, arguments: GeneratedContent, argumentsJSON: String) async throws {
        try await pass(
            facts: InnerCallFacts.facts(of: tool), operation: OperationLookup.operation(of: tool, arguments: arguments),
            argumentsJSON: argumentsJSON)
    }

    /// Asks the check about one call with known facts. The call runs only when
    /// the check allows it and the run is not cancelled.
    ///
    /// - Parameters:
    ///   - facts: What the call does.
    ///   - operation: The operation that the call runs, or `nil`.
    ///   - argumentsJSON: The arguments of the call as JSON.
    /// - Throws: ``InnerCallDenied`` for a denied call, and `CancellationError`
    ///   when the run was cancelled during the check.
    func pass(facts: [OperationFact], operation: OperationDescriptor?, argumentsJSON: String) async throws {
        let call = InnerCall(
            path: callName.path, op: callName.op, argumentsJSON: argumentsJSON, facts: facts, operation: operation)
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

/// The facts of each kind of binding of a snippet.
enum InnerCallFacts {
    /// The facts that change nothing that a later call can see.
    static let readOnlyFacts: Set<OperationFact> = [.read, .network]

    /// The facts of a call that nothing declares: each fact, also `read`.
    /// The host cannot know what such a call does, so each deny rule sees it,
    /// also a rule about a read: the rule gate fails closed for an unresolved
    /// operation (the decision of the user, 2026-12-07). The call is not
    /// refused: it runs when the check allows it. `RuleWork.unknownFacts` of
    /// FoundationModelsRules is the same set, with the fact `first-read` that
    /// only Rules has: `InnerCall.isUnresolved` tells the host to give it.
    static let unknown = OperationFact.allCases

    /// The facts of a shell command: each fact, because a command can read,
    /// change and delete files, use the network, send mail and start another
    /// agent. The host also gets the command itself in the arguments.
    static let shellFacts = OperationFact.allCases

    /// The facts of one call of a tool.
    ///
    /// - Parameter tool: The tool of the call.
    /// - Returns: The facts: the table of the built-in tools, the operation of
    ///   a tool of one operation (a verb of an operation tool, or a
    ///   `SingleOperationTool` of the host), else ``unknown``. A `graphql`
    ///   call has ``unknown``: it is one call, whatever its document says.
    ///
    /// A tool of an MCP server has ``unknown``, whatever its hints say. A hint
    /// (`readOnlyHint`, `destructiveHint`, `openWorldHint`) is the claim of
    /// the server, which is the thing that the rules check, so a hint never
    /// removes a fact (the rule gate fails closed, the decision of the user,
    /// 2026-12-07). A tool inside a wrapper has ``unknown`` too: the wrapper
    /// can do more than the tool beneath it.
    static func facts(of tool: any Tool) -> [OperationFact] {
        if let builtIn = builtInFacts(of: tool) {
            return builtIn
        }
        if let single = tool as? any SingleOperationTool {
            return facts(of: single.operation)
        }
        return unknown
    }

    /// The facts of the operation of a tool of one operation.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: ``unknown`` for an operation that does not only read and
    ///   declares no facts: Extras gives such an operation `change` only,
    ///   which is a guess that a rule about a delete or a send does not see.
    ///   Else the facts of the operation.
    static func facts(of operation: OperationDescriptor) -> [OperationFact] {
        operation.declaredFacts.isEmpty && !operation.isReadOnly ? unknown : operation.facts
    }

    /// The facts of each built-in tool of this package that is not an
    /// operation, by the type of the tool: one table, so that a test can
    /// check that each tool of a full registry has its facts
    /// (`InnerCallCheckTests`). A verb of a noun tool of this package is an
    /// `OperationVerbTool`, a `SingleOperationTool` with the facts of its
    /// operation, so it is not in the table.
    static let builtInFactsTable: [ObjectIdentifier: [OperationFact]] = [
        ObjectIdentifier(SearchToolsTool.self): [.read]
    ]

    /// The facts of a built-in tool of this package that is not an
    /// operation: what a call of it does.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The facts, or `nil` for a tool that is not in the table.
    static func builtInFacts(of tool: any Tool) -> [OperationFact]? {
        builtInFactsTable[ObjectIdentifier(type(of: tool))]
    }
}
