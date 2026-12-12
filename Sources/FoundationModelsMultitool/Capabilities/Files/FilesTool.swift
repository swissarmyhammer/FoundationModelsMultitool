// `FilesTool` — the `files` noun tool: the operations that search, read,
// write, edit, list and trash the files of one session root, in the
// `@Operation` form (Q8 of the unified namespace: the plain capability tools
// become noun tools).
//
// The tool has the form of `SessionsTool`: a public struct that holds an
// `OperationTool` of its operations. Each operation does its work with the
// engines of the files capability (`Read`, `Write`, `Edit`, `Patch`, `List`,
// `Glob`, `Grep`, `Delete`, `RemoveDirectory`) over one `FileContext`, so the
// tool and the `files` GraphQL endpoint have one set of engines and one set
// of correctives.
//
// The files capability mounts this tool as its one tool
// (`MultiTool.Builder.withFiles(root:deniedPaths:folderWatch:)`).

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// The `files` tool: search, read, write, edit, list and trash the files of
/// one session root.
///
/// The operations are ``operations``: `search files`, `read file`,
/// `write file`, `edit file`, `list files` and `trash file`. Each answer is
/// the JSON text of the result. A refusal stays in the answer as its
/// `correction` field, which the model reads in the same turn; it is never a
/// thrown error.
///
/// The names of the parameters come from the table of the noun `file`
/// (``FileNames/file``), so `file` and `filePath` are names of `path`, and
/// `oldText` and `newText` are names of `find` and `replace`. A verb of the
/// table that names a verb of the files capability runs the operation that
/// does its work (``FileNames/toolOperationVerbAliases``): `cat file` runs
/// `read file`, and `delete file` runs `trash file`.
///
/// `list files` and `search files` give pages of `ListPaging`: `limit` is the
/// size of the page, and `cursor` is the `nextCursor` of the page before.
public struct FilesTool: Tool, OperationDescribing {
    /// The raw payload: an `op` and the fields of one operation.
    public typealias Arguments = GeneratedContent

    /// The JSON text of the result of the operation.
    public typealias Output = String

    /// The model-facing name of the tool, and the noun of its verbs in code
    /// mode.
    static let toolName = "files"

    /// The operations of the tool, in the order of the schema.
    static let operations: [AnyOperation<FileContext>] = [
        AnyOperation(SearchFiles.self),
        AnyOperation(ReadFile.self),
        AnyOperation(WriteFile.self),
        AnyOperation(EditFile.self),
        AnyOperation(ListFiles.self),
        AnyOperation(TrashFile.self),
    ]

    /// The tool that resolves and dispatches each call.
    let operationTool: OperationTool<FileContext>

    /// The session context of each operation.
    let context: FileContext

    /// The check of ``checkingContentReads(with:)``, or `nil`.
    private var contentReadCheck: InnerCallCheck?

    /// Makes the `files` tool over one session root.
    ///
    /// The arguments are the arguments of ``FilesCapability``, and they have
    /// the same meaning: the tool makes one `FileContext` from them.
    ///
    /// - Parameters:
    ///   - root: The session working directory: the boundary of each path,
    ///     and the base of a relative path.
    ///   - additionalRoots: More boundaries that a path can be in. The
    ///     default, empty, keeps each path in `root`.
    ///   - readOnly: Whether `write file`, `edit file` and `trash file` give a
    ///     correction and change nothing. The default is `false`.
    ///   - allowSymlinks: Whether the path guard follows a symlink. The
    ///     default, `false`, refuses it.
    ///   - recordsChanges: Whether the operations that change files record
    ///     their changes, as the verbs of the capability do. The default is
    ///     `false`.
    ///   - excludePatterns: The host exclude patterns, in gitignore syntax,
    ///     relative to `root`. `search files` and `list files` skip each file
    ///     that they name. The default, empty, excludes nothing.
    ///   - deniedPaths: The paths that each operation refuses, with each path
    ///     below a denied folder (``FilesDeniedPaths``). No default: a caller
    ///     that denies nothing gives ``FilesDeniedPaths/none``.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    public init(
        root: URL,
        additionalRoots: Set<URL> = [],
        readOnly: Bool = false,
        allowSymlinks: Bool = false,
        recordsChanges: Bool = false,
        excludePatterns: [String] = [],
        deniedPaths: FilesDeniedPaths
    ) throws {
        try self.init(
            context: FileContext(
                root: root, additionalRoots: additionalRoots, readOnly: readOnly, allowSymlinks: allowSymlinks,
                recordsChanges: recordsChanges, excludePatterns: excludePatterns, deniedPaths: deniedPaths))
    }

    /// Makes the `files` tool over a session context, so the tool and the
    /// `files` GraphQL endpoint of a files capability share one context.
    ///
    /// - Parameter context: The session context of each operation.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    init(context: FileContext) throws {
        self.context = context
        operationTool = try OperationTool(
            name: Self.toolName,
            description: FilesToolText.toolDescription,
            context: context,
            operations: Self.operations,
            resolver: OperationResolver(nouns: [FileNames.file], verbAliases: FileNames.toolOperationVerbAliases),
            namesOperationsInTexts: true)
    }

    /// A copy of the tool whose direct calls ask `check` about the files that
    /// they touch, and about `read file` before they edit a file by its
    /// content.
    ///
    /// A host checks a direct call of the tool itself, with the one operation
    /// of the call, for example `edit file`. The answer of an edit by content
    /// also tells about the text of the file, which a rule on `read file` must
    /// stop. So the tool asks `check` about `read file` of that file, as a call
    /// inside a `runCode` snippet does
    /// (`MultiTool.Builder.withInnerCallCheck(_:)`): give the same check to
    /// the two. On a denial a find/replace edit, and a patch that updates the
    /// file, change nothing and give one refusal with the code
    /// `FILE_EDIT_NEEDS_READ`. A write of the whole content still runs.
    ///
    /// A call that names a file also asks `check` about its own operation
    /// before it runs, with the real places of its files under `readPaths`
    /// (``TouchedPaths``): the check of the host saw the paths only as the
    /// caller wrote them. A patch that cannot be read is refused with the code
    /// `PATHS_NOT_CHECKED`. A call that reaches files that its arguments do not
    /// name, for example a search of the session folder, asks the check again
    /// about them before it gives its answer.
    ///
    /// A call inside a snippet, and ``perform(_:)``, do not ask this check:
    /// the check of the registry sees them.
    ///
    /// - Parameter check: The check of the host.
    /// - Returns: The tool. It shares each state with this tool.
    public func checkingContentReads(with check: @escaping InnerCallCheck) -> FilesTool {
        var tool = self
        tool.contentReadCheck = check
        return tool
    }

    /// The model-facing name of the tool: `files`.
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
    /// An op that names `trash file` by a word that says delete, for example
    /// `delete file` or `rm file`, has the fact `delete` too, so a rule about
    /// a delete sees the call.
    ///
    /// - Parameter arguments: The payload of the model call.
    /// - Returns: The descriptor, or `nil` when the call runs no operation.
    public func operationDescriptor(for arguments: GeneratedContent) -> OperationDescriptor? {
        operationTool.operationDescriptorByItsOp(for: arguments)
    }

    /// Resolves `arguments` to one operation and dispatches it.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The JSON text of the result, or the text of a refusal of
    ///   the resolver.
    /// - Throws: The error of `OperationTool.call(arguments:)`, or of
    ///   ``normalized(_:)``.
    public func call(arguments: GeneratedContent) async throws -> String {
        let payload = try normalized(arguments)
        guard let contentReadCheck else {
            return try await operationTool.call(arguments: payload)
        }
        return try await ReadAccess.asking(contentReadCheck) {
            try await answer(to: payload, asking: contentReadCheck)
        }
    }

    /// Runs a direct call under the check of the host: it asks about the call
    /// with the files that it touches before it runs, and about the files that
    /// it reached before its answer leaves.
    ///
    /// - Parameters:
    ///   - payload: The payload that the operation tool runs.
    ///   - check: The check of the host.
    /// - Returns: The answer, or the text of the denial.
    /// - Throws: What `OperationTool.call(arguments:)` and
    ///   `OperationVerbTool.init` throw.
    private func answer(to payload: GeneratedContent, asking check: @escaping InnerCallCheck) async throws -> String {
        guard let operation = operationDescriptor(for: payload) else {
            return try await operationTool.call(arguments: payload)
        }
        let verb = try OperationVerbTool(parent: self, descriptor: operation)
        let gate = InnerCallGate(
            check: check,
            callName: InnerCallName(
                path: "\(name).\(verb.name)", tool: name, op: operation.opString, identifierField: nil),
            logger: MultitoolTelemetry.Scope.current.logger)
        let written = SecretArgumentPaths.markingSecretKeys(
            ofBuiltInArguments: ParameterReader.payload(of: payload).jsonString)
        let paths: [String]
        do {
            paths = try TouchedPaths.paths(
                ofArguments: ArgumentsObject.object(of: written.text),
                removing: operation.opString == TrashFile.opString, using: context.pathGuard)
        } catch {
            return InnerCallDenied(code: UnreadablePaths.code, message: error.message).description
        }
        let call = InnerCall(
            path: gate.callName.path, op: gate.callName.op,
            argumentsJSON: ArgumentsObject.json(written.text, reading: paths),
            facts: InnerCallFacts.facts(of: operation), operation: operation, hidesText: written.hidesText)
        let questions = ReadQuestions()
        questions.add(gate.question(about: call))
        do {
            if !paths.isEmpty {
                try await gate.ask(call)
            }
            return try await ReadReach.asking(questions) { try await operationTool.call(arguments: payload) }
        } catch let denied as InnerCallDenied {
            return denied.description
        } catch let refusal as ReadReachRefusal {
            return refusal.description
        }
    }

    /// Dispatches one operation for a host, as a `runCode` verb does.
    ///
    /// - Parameter arguments: The payload with the `op` key and the fields of
    ///   one operation.
    /// - Returns: The JSON text of the result.
    /// - Throws: The refusal of `OperationTool.perform(_:)` for a payload
    ///   that names no operation or lacks a required field.
    public func perform(_ arguments: GeneratedContent) async throws -> String {
        try await operationTool.perform(normalized(arguments))
    }

    /// The payload with the spellings of each parameter read, and then one
    /// string for an array of strings wrapped in an array, in the order of a
    /// snippet call in `ToolInvoker`: `find: "old"` is `find: ["old"]`.
    ///
    /// The spellings come first, because a wrapped blank text is a list, which
    /// is a value: `find: ""` would hide an `oldText` with a value.
    ///
    /// - Parameter arguments: The payload of the call.
    /// - Returns: The payload in one `arguments` key, or `arguments` with no
    ///   change when it names no operation or gives a conflict, which the
    ///   resolver of the operations answers.
    /// - Throws: The error of `ToolInvoker` for a schema that does not
    ///   decode.
    private func normalized(_ arguments: GeneratedContent) throws -> GeneratedContent {
        let payload = ParameterReader.payload(of: arguments)
        guard case .structure(let fields, _) = payload.kind,
            let operation = operationTool.operationDescriptor(for: payload),
            let reading = try? ParameterReader.read(fields, for: Self.spellings(of: operation))
        else {
            return arguments
        }
        let read = reading.merged
        let wrapped = try ToolInvoker.wrappingStringsInStringArrays(
            GeneratedContent(kind: .structure(properties: read, orderedKeys: read.keys.sorted())), of: parameters,
            toolName: name)
        // The resolver takes a payload out of one `arguments` key, and no more than one. With no new key, it would
        // take a second `arguments` key of the model away.
        return GeneratedContent(properties: ["arguments": wrapped])
    }

    /// The spellings of the parameters of an operation.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: One value for each parameter.
    private static func spellings(of operation: OperationDescriptor) -> [ParameterSpellings] {
        operation.parameters.map { parameter in
            ParameterSpellings(
                name: parameter.name, aliases: parameter.aliases, acceptsEmptyText: parameter.acceptsEmptyText)
        }
    }
}

extension FilesTool: FileTouching {
    /// The guard of the files of the tool.
    var touchedPathGuard: PathGuard {
        context.pathGuard
    }
}
