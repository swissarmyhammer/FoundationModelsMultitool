// `ShellTool` — the `shell` operation tool: `run shell`, `read shell` and
// `search shell` in one tool with an `op` (the unified namespace, the user
// decision of 2026-12-08).
//
// The tool has the shape of `SessionsTool`: a public struct that holds an
// `OperationTool` of its operations. Each operation calls one verb of
// `tools.shell` (`ShellToolOperations.swift`), thus the tool adds no rule of
// its own to a run, a read or a search.
//
// The shell capability mounts this tool as its one tool
// (`MultiTool.Builder.withShell(...)`), so its operations render as
// `tools.shell.run`, `tools.shell.read` and `tools.shell.search`.
//
// **`run shell` is `Execute`, also in the background.** The operation declares
// the background mount of `Execute`, and the tool forwards the mount of each
// call, the kind of the run and the canceler of the run to the host. Thus a
// long command answers with the pending envelope, and a cancel kills its
// process group, as a call of `tools.shell.run` does.

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// The `shell` tool: run a shell command, read its stored output by line
/// number, and search the stored output of the commands of the session.
///
/// The operations are ``operations``: `run shell` (also `start shell`,
/// `use shell` and `execute command`), `read shell` (also `getLines`) and
/// `search shell` (also `grepHistory`). The parameters take the names of
/// ``ShellNames/shell``, for example `cmd` for `command` and `regex` for
/// `pattern`. Each answer is the JSON text of the answer of the verb of
/// `tools.shell` that the operation calls. An error that the model can
/// correct is in band, as a `correction` field.
///
/// **The tool is a value type, and a host copies it.** Each copy shares the
/// store and the process registry of the runner that it got.
public struct ShellTool: Tool, OperationDescribing {
    /// The raw payload: an `op` and the fields of one operation.
    public typealias Arguments = GeneratedContent

    /// The answer of the operation, or a corrective text.
    public typealias Output = String

    /// The model-facing name of the tool: the noun of the shell.
    static let toolName = ShellNames.group

    /// The description that the model reads.
    static let toolDescription = """
        The shell of the session: run a command, then read and search what it printed. run shell runs one \
        command and answers with its commandID; read shell reads the stored output of one command by line \
        number; search shell searches the stored output of the commands of this session.
        """

    /// The parameter of `run shell` that holds the command.
    private static let commandParameter = "command"

    /// The operations of the tool, in the order of the schema.
    static let operations: [AnyOperation<ShellVerbs>] = [
        AnyOperation(RunShell.self),
        AnyOperation(ReadShell.self),
        AnyOperation(SearchShell.self),
    ]

    /// The tool that resolves and dispatches each call.
    private let operationTool: OperationTool<ShellVerbs>

    /// The engines that the operations call, over the one runner of the
    /// tool and its store.
    let verbs: ShellVerbs

    /// Makes the `shell` tool over a store that a shell capability can share.
    ///
    /// - Parameters:
    ///   - store: The history and output store the tool records into.
    ///   - sessionID: The session the tool runs commands for, read each time
    ///     a command runs, or `nil` — the default — for none. See
    ///     `ShellCapability.init(store:sessionID:outputChunkStream:defaultWorkingDirectory:)`.
    ///   - outputChunkStream: The live view of the output a subscribed host
    ///     reads. The default, `nil`, tees nothing.
    ///   - defaultWorkingDirectory: The directory a command runs in when the
    ///     call gives none. The default, `nil`, keeps the current directory of
    ///     this process.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    public init(
        store: ShellStore,
        sessionID: @escaping @Sendable () -> String? = { nil },
        outputChunkStream: ShellOutputChunkStream? = nil,
        defaultWorkingDirectory: URL? = nil
    ) throws {
        try self.init(
            runner: ShellRunner(
                store: store, sessionID: sessionID, outputChunkStream: outputChunkStream,
                defaultWorkingDirectory: defaultWorkingDirectory, runWillSpawn: { _ in }))
    }

    /// Makes the `shell` tool over one configured runner. A test gives a
    /// runner with a process registry of its own here.
    ///
    /// - Parameter runner: The runner each command of `run shell` spawns
    ///   through.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    init(runner: ShellRunner) throws {
        verbs = ShellVerbs(runner: runner)
        operationTool = try OperationTool(
            name: Self.toolName,
            description: Self.toolDescription,
            context: verbs,
            operations: Self.operations,
            resolver: OperationResolver(nouns: [ShellNames.shell]),
            namesOperationsInTexts: true)
    }

    /// The model-facing name of the tool: `shell`.
    public var name: String {
        operationTool.name
    }

    /// The description that the model reads.
    public var description: String {
        operationTool.description
    }

    /// The fused schema of the operations.
    public var parameters: GenerationSchema {
        operationTool.parameters
    }

    /// Whether FoundationModels puts ``parameters`` into the prompt. The same
    /// value as the operation tool.
    public var includesSchemaInInstructions: Bool {
        operationTool.includesSchemaInInstructions
    }

    /// One descriptor for each operation, in tool order.
    public var operationDescriptors: [OperationDescriptor] {
        operationTool.operationDescriptors
    }

    /// The descriptor of the operation that ``call(arguments:)`` runs for
    /// `arguments`: the answer of the operation tool, which reads the short
    /// form, the verb synonyms and the verb families.
    ///
    /// - Parameter arguments: The payload of the model call.
    /// - Returns: The descriptor, or `nil` when the call runs no operation.
    public func operationDescriptor(for arguments: GeneratedContent) -> OperationDescriptor? {
        operationTool.operationDescriptor(for: arguments)
    }

    /// Resolves `arguments` to one operation and dispatches it.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The JSON text of the answer of the operation, or a
    ///   corrective text.
    /// - Throws: The error of `OperationTool.call(arguments:)`.
    public func call(arguments: GeneratedContent) async throws -> String {
        OperationToolAnswer.plainText(of: try await operationTool.call(arguments: arguments))
    }

    /// Dispatches one operation for a host, as a `runCode` verb does.
    ///
    /// - Parameter arguments: The payload with the `op` key and the fields of
    ///   one operation.
    /// - Returns: The JSON text of the answer of the operation.
    /// - Throws: The refusal of `OperationTool.perform(_:)`.
    public func perform(_ arguments: GeneratedContent) async throws -> String {
        OperationToolAnswer.plainText(of: try await operationTool.perform(arguments))
    }
}

// MARK: - The run of `run shell`

extension ShellTool: BackgroundTool {
    /// The mount of the operation that the call runs: the background mount of
    /// `Execute` for `run shell`, and the synchronous mount for `read shell`,
    /// `search shell` and a call that names no operation.
    ///
    /// - Parameter arguments: The payload with the `op` key.
    /// - Returns: The mount of the call.
    public func mount(for arguments: GeneratedContent) -> ToolMount? {
        operationTool.mount(for: arguments)
    }

    /// The kind of a background call: an OS process group, as `Execute`
    /// declares. Only `run shell` runs in the background.
    public var runKind: RunKind {
        verbs.execute.runKind
    }

    /// The canceler of a background run: the canceler of `Execute`, which
    /// kills the process group of the command.
    ///
    /// - Parameter completionToken: The completion token of the run to stop.
    /// - Returns: The canceler of that run.
    public func canceler(
        forCompletionToken completionToken: String
    ) -> (@Sendable () async -> OperationOutcome)? {
        verbs.execute.canceler(forCompletionToken: completionToken)
    }

    /// The description that the pending envelope names the call by:
    /// `run shell` and the full first line of the command.
    ///
    /// - Parameter arguments: The arguments of the call.
    /// - Returns: The description, or `nil` when the call holds no command.
    public func callDescription(for arguments: GeneratedContent) -> String? {
        CallDescription.string(Self.commandParameter, of: arguments).map {
            CallDescription.of(verb: RunShell.opString, text: $0)
        }
    }
}

// MARK: - The names and the snippet value

extension ShellTool: AliasTableOwning {
    /// The table of the noun of the tool: ``ShellNames/shell``. The verb of
    /// each operation in a snippet takes its parameter aliases.
    var aliasTables: [NounAliasTable] {
        [ShellNames.shell]
    }
}

extension ShellTool: OperationSnippetShaping {
    /// The value that a snippet gets for an answer of `run shell`: the value
    /// that `Execute` gives a snippet, with the whole stored output.
    ///
    /// - Parameters:
    ///   - answer: The text that the operation gave.
    ///   - opString: The op string of the operation.
    /// - Returns: The value of `Execute` for `run shell`, else `nil`.
    func snippetValue(ofAnswer answer: String, forOperation opString: String) async -> InterpreterValue? {
        guard opString == RunShell.opString else {
            return nil
        }
        return await verbs.execute.snippetValue(ofOutput: answer)
    }
}

extension ShellTool {
    /// The store of the shell commands behind a mounted tool: the store of
    /// the `shell` noun tool that an operation verb of the registry presents,
    /// or of an `Execute` engine that a caller mounts as a tool (the tests of
    /// the engine do).
    ///
    /// - Parameter tool: A tool of the registry.
    /// - Returns: The store, or `nil` when `tool` runs no shell command.
    static func state(behind tool: any Tool) -> ShellState? {
        if let execute = tool as? Execute {
            return execute.runner.state
        }
        return ((tool as? OperationVerbTool)?.parent as? ShellTool)?.verbs.execute.runner.state
    }

    /// Tells whether `tool` runs a shell command, and so identifies its run
    /// by the field `commandID`: an `Execute` engine, or the verb `run` of
    /// the `shell` noun tool.
    ///
    /// - Parameter tool: A tool of the registry.
    /// - Returns: `true` when a call of `tool` starts a command.
    static func runsCommands(_ tool: any Tool) -> Bool {
        if tool is Execute {
            return true
        }
        guard let verb = tool as? OperationVerbTool, verb.parent is ShellTool else {
            return false
        }
        return verb.descriptor.verb == RunShell.verb
    }
}
