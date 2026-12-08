// `InnerCallCheck` — the check of the host before each call inside a
// `runCode` snippet (the rule gate of ACPAgent, card ^drzap7y).
//
// A call inside a snippet runs from a callback of the interpreter, outside the
// task tree of the tool call of the model, so the host sees only the text of
// the whole snippet. This hook gives the host each call before it runs: its
// path, its op, its arguments as JSON, what it does (``OperationFact``), and
// the operation that it runs (``OperationDescriptor``), when the tool tells it.
// The host gives the check with `MultiTool.Builder.withInnerCallCheck(_:)`.
// With no check, each call runs as before.
//
// Each binding of a snippet passes the check: a tool checks the arguments that
// it runs with, in `ToolInvoker.invokeNoting`, after the merge of positional
// values, the renames and the joins, and just before the call; the nested
// `runCode` checks its code at its binding. `InnerCallCheckTests` calls each
// path of a registry, so a new capability cannot go round the check.

import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Logging

/// One call inside a `runCode` snippet, before it runs.
public struct InnerCall: Sendable, Equatable {
    /// The path of the call in the snippet, for example `shell.execute` or
    /// `files.delete`.
    public let path: String

    /// The op of the call: `"verb noun"` for a verb registered under a noun,
    /// else the name of the tool.
    public let op: String

    /// The arguments of the call as JSON: for a tool, the object that the tool
    /// runs with, after the merge of positional values, the renames of other
    /// names (for example `cmd` is `command`) and the joins; for the nested
    /// `runCode`, the code.
    public let argumentsJSON: String

    /// `true` when the call changes nothing that the user, another session or
    /// a later call can see: its ``facts`` are not empty and hold only `read`
    /// and `network`, as Extras counts a read. A host that must stop each
    /// network call reads ``facts``, not this value.
    public let isReadOnly: Bool

    /// What the call does, for the deny rules. A call whose facts are not
    /// known has `[.change]`, as Extras gives for an operation with no mark.
    public let facts: [OperationFact]

    /// The operation that the call runs, as `OperationLookup` of Extras gives
    /// it for the tool of the call: the operation of a verb
    /// (`tools.files.edit` is `edit file`), the operation that an operation
    /// tool resolves for the arguments, or `nil` when the tool is neither, the
    /// tool refuses the arguments, or the call is the nested `runCode`.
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

    /// Asks the check about one call. The call runs only when the check
    /// allows it and the run is not cancelled.
    ///
    /// - Parameters:
    ///   - tool: The tool of the call, for its facts and its operation, or
    ///     `nil` for the nested `runCode`.
    ///   - arguments: The arguments of the call, from which an operation tool
    ///     resolves its operation, or `nil` for the nested `runCode`.
    ///   - argumentsJSON: The arguments of the call as JSON.
    /// - Throws: ``InnerCallDenied`` for a denied call, and `CancellationError`
    ///   when the run was cancelled during the check.
    func pass(_ tool: (any Tool)?, arguments: GeneratedContent?, argumentsJSON: String) async throws {
        let facts = tool.map { InnerCallFacts.facts(of: $0, argumentsJSON: argumentsJSON) } ?? InnerCallFacts.unknown
        let operation = tool.flatMap { OperationLookup.operation(of: $0, arguments: arguments) }
        let call = InnerCall(
            path: callName.path, op: callName.op, argumentsJSON: argumentsJSON, facts: facts, operation: operation)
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

    /// Wraps the binding of the nested `runCode` in the check: its argument is
    /// the code, which the check gets as it is.
    ///
    /// - Parameters:
    ///   - function: The binding.
    ///   - gate: The gate, or `nil` for no check.
    /// - Returns: The binding with the check, or `function` with no check.
    static func checking(_ function: AsyncHostFunction, with gate: InnerCallGate?) -> AsyncHostFunction {
        guard let gate else {
            return function
        }
        return AsyncHostFunction(name: function.name) { arguments in
            try await gate.pass(nil, arguments: nil, argumentsJSON: try InnerCallFacts.json(of: arguments))
            return try await function.call(arguments)
        }
    }
}

/// The facts of each kind of binding of a snippet.
enum InnerCallFacts {
    /// The facts that change nothing that a later call can see.
    static let readOnlyFacts: Set<OperationFact> = [.read, .network]

    /// The facts of a call that nothing declares, as Extras gives for an
    /// operation with no mark.
    static let unknown: [OperationFact] = [.change]

    /// The facts of a shell command: each fact, because a command can read,
    /// change and delete files, use the network, send mail and start another
    /// agent. The host also gets the command itself in the arguments.
    static let shellFacts = OperationFact.allCases

    /// The facts of one call of a tool.
    ///
    /// - Parameters:
    ///   - tool: The tool of the call.
    ///   - argumentsJSON: The arguments of the call as JSON, which a GraphQL
    ///     tool reads for the kind of its document.
    /// - Returns: The facts: the table of the built-in verbs, the operation of
    ///   a tool of one operation (a verb of an operation tool, or a
    ///   `SingleOperationTool` of the host), the hints of an MCP tool, the kind
    ///   of a GraphQL document, else ``unknown``.
    static func facts(of tool: any Tool, argumentsJSON: String) -> [OperationFact] {
        if let builtIn = builtInFacts(of: tool) {
            return builtIn
        }
        switch tool {
        case let single as any SingleOperationTool:
            return single.operation.facts
        case let mcp as MCPTool:
            return facts(of: mcp.entry.annotations)
        case is GraphQLTool, is UnifiedGraphQLTool:
            return graphQLFacts(of: argumentsJSON)
        default:
            return unknown
        }
    }

    /// The facts of each built-in verb of this package, by the type of the
    /// verb: one table, so that a test can check that each built-in verb has
    /// its facts (`InnerCallCheckTests`).
    static let builtInFactsTable: [ObjectIdentifier: [OperationFact]] = {
        let read: [any Tool.Type] = [
            Read.self, List.self, Glob.self, Grep.self, Log.self, Branches.self, Blame.self, Show.self, Changes.self,
            Commit.self, Status.self, Diff.self, GetLines.self, GrepHistory.self, Variables.self, OperatingSystem.self,
            Now.self, ListSnapshots.self, SearchToolsTool.self,
        ]
        let change: [any Tool.Type] = [Write.self, Edit.self, MakeDirectory.self, TakeSnapshot.self]
        let delete: [any Tool.Type] = [Patch.self, Delete.self, RemoveDirectory.self, RollbackSnapshot.self]
        let network: [any Tool.Type] = [Fetch.self, Search.self]
        let groups: [([any Tool.Type], [OperationFact])] = [
            (read, [.read]), (change, [.change]), (delete, [.change, .delete]), (network, [.read, .network]),
            ([Execute.self], shellFacts),
        ]
        return Dictionary(
            uniqueKeysWithValues: groups.flatMap { types, facts in types.map { (ObjectIdentifier($0), facts) } })
    }()

    /// The facts of a built-in verb of this package: what a call of it does.
    ///
    /// - Parameter tool: The tool.
    /// - Returns: The facts, or `nil` for a tool that is not a built-in verb.
    static func builtInFacts(of tool: any Tool) -> [OperationFact]? {
        builtInFactsTable[ObjectIdentifier(type(of: tool))]
    }

    /// The facts of a tool of an MCP server, from the hints of the server. A
    /// hint that the server does not give has the default of the MCP
    /// specification: `readOnlyHint` false, `destructiveHint` true and
    /// `openWorldHint` true.
    ///
    /// - Parameter annotations: The hints of the tool.
    /// - Returns: `read` for a tool that says it only reads, else `change`,
    ///   with `delete` unless the tool says it does not destroy; and `network`
    ///   unless the tool says it stays in a closed world.
    static func facts(of annotations: ToolAnnotations) -> [OperationFact] {
        var facts: [OperationFact]
        if annotations.readOnlyHint == true {
            facts = [.read]
        } else if annotations.destructiveHint == false {
            facts = unknown
        } else {
            facts = [.change, .delete]
        }
        if annotations.openWorldHint != false {
            facts.append(.network)
        }
        return facts
    }

    /// The facts of a call of a GraphQL tool: `read` for a document with only
    /// queries, else `change`.
    ///
    /// - Parameter argumentsJSON: The arguments of the call as JSON.
    /// - Returns: The facts.
    static func graphQLFacts(of argumentsJSON: String) -> [OperationFact] {
        guard let data = argumentsJSON.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let document = object["query"] as? String,
            let parsed = try? parse(source: document)
        else {
            return unknown
        }
        let operations = parsed.definitions.compactMap { $0 as? OperationDefinition }
        let onlyQueries = !operations.isEmpty && operations.allSatisfy { $0.operation == .query }
        return onlyQueries ? [.read] : unknown
    }

    /// The arguments of a call as JSON: one value for one argument, else an
    /// array of the values, with sorted keys.
    ///
    /// - Parameter arguments: The arguments that the snippet gave.
    /// - Returns: The JSON text.
    /// - Throws: ``InnerCallDenied`` with the code ``notEncodableCode`` when
    ///   the arguments do not encode: the check cannot see them, so the call
    ///   does not run. Today each `InterpreterValue` encodes (a number that is
    ///   not finite is `null`), so no test reaches this; it keeps the check
    ///   from a call with no arguments to read if the encoding changes.
    static func json(of arguments: [InterpreterValue]) throws -> String {
        let value: InterpreterValue = arguments.count == 1 ? arguments[0] : .array(arguments)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else {
            throw InnerCallDenied(
                code: notEncodableCode, message: "The arguments of the call do not encode as JSON, so the check cannot "
                    + "read them.")
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// The code of a call whose arguments the check cannot read.
    static let notEncodableCode = "ARGUMENTS_NOT_ENCODABLE"
}
