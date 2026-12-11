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
// No call that gives a secret value reaches the check: it is refused first
// (`ModelSecretValueCheck.refusal(ofSnippetCall:arguments:)`).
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
import GraphQL
import Logging
import ULID

/// One call inside a `runCode` snippet, before it runs.
///
/// A call that gives the content of other reads comes to the check one more
/// time for each of them, with the operation of that read: a call of
/// `tools.sessions.read` comes as `read session`, and then as `read message`.
/// A direct call of a `sessions` tool with a check
/// (`SessionsTool.checkingContentReads(with:)`) gives the check those other
/// reads, because the host checks the call itself. It also gives the call
/// itself when the host does not see its session in a proved form, for example
/// a call that names no session.
public struct InnerCall: Sendable, Equatable {
    /// The path of the call in the snippet, for example `shell.execute` or
    /// `files.delete`. The call of a sandbox global has the name of the global,
    /// for example `notify`.
    public let path: String

    /// The op of the call: `"verb noun"` for a verb registered under a noun,
    /// else the name of the tool.
    public let op: String

    /// The arguments of the call as JSON: the object that the tool runs with,
    /// after the merge of positional values, the renames of other names (for
    /// example `cmd` is `command`) and the joins.
    ///
    /// A call of the `sessions` tool names its session here in a proved form,
    /// so that a rule that is limited to one session can compare it. A call
    /// that names no session and acts on the caller session has the id of the
    /// caller session. A session id has the form of `ULID`. A name that is not
    /// a session id is under `sessionReference`, and the call then has no
    /// session id: such a rule must select the call (fail closed).
    ///
    /// A call of a file operation has `readPaths` from the first question: a
    /// list with the real absolute path of each file and folder that its
    /// arguments name (a patch: each header), each symbolic link followed, and
    /// for a removal the content of a folder (`TouchedPaths`). A rule about a
    /// folder reads these, because the other arguments hold the paths as the
    /// caller wrote them.
    ///
    /// The check gets a call that reads files a second time, after the work
    /// and before the result leaves it: the same call, whose arguments also
    /// have `readPaths`, a list with the absolute path of each file that the
    /// call reached (`ReadReach`). A deny of it holds the result back. Thus a
    /// rule about a folder sees each file, also of a call whose arguments
    /// name none: a search, a diff, a git read.
    public let argumentsJSON: String

    /// `true` when the call changes nothing that the user, another session or
    /// a later call can see: its ``facts`` are not empty and hold only `read`
    /// and `network`, as Extras counts a read. A host that must stop each
    /// network call reads ``facts``, not this value.
    public let isReadOnly: Bool

    /// `true` when the call is unresolved: it has each fact of
    /// `OperationFact`, because what it does is not known (a tool of an MCP
    /// server, a tool of no known kind, a GraphQL document that is not only
    /// queries, an operation that changes something and declares no facts) or
    /// because it can do each thing (a shell command).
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

extension InnerCall {
    /// This call with the files that it reaches in its arguments, under
    /// ``ReadReach/pathsKey``. Each other value is the same.
    ///
    /// - Parameter paths: The files, each as an absolute path.
    /// - Returns: The call.
    fileprivate func reading(_ paths: [String]) -> InnerCall {
        InnerCall(
            path: path, op: op, argumentsJSON: ArgumentsObject.json(argumentsJSON, reading: paths), facts: facts,
            operation: operation)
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

    /// Asks the check about one call, and about each other read of the
    /// content that it gives (``ContentReadingTool``). The call runs only when
    /// the check allows each one and the run is not cancelled.
    ///
    /// - Parameters:
    ///   - tool: The tool of the call, for its facts and its operation.
    ///   - arguments: The arguments of the call, from which an operation tool
    ///     resolves its operation.
    ///   - argumentsJSON: The arguments of the call as JSON.
    ///   - caller: The session that makes the call, or `nil` for none.
    /// - Throws: ``InnerCallDenied`` for a denied call, and `CancellationError`
    ///   when the run was cancelled during the check.
    func pass(_ tool: any Tool, arguments: GeneratedContent, argumentsJSON: String, caller: ULID?) async throws {
        let operation = OperationLookup.operation(of: tool, arguments: arguments)
        let checked =
            operation.flatMap { operation in
                ContentReads.tool(in: tool)?
                    .checkedArgumentsJSON(of: operation, argumentsJSON: argumentsJSON, caller: caller)
            } ?? argumentsJSON
        // The check gets the files that the call touches, before the call runs (``TouchedPaths``).
        let touching: String
        do {
            let paths = try await InnerCallPaths.paths(of: tool, operation: operation, argumentsJSON: argumentsJSON)
            touching = ArgumentsObject.json(checked, reading: paths)
        } catch {
            throw InnerCallDenied(code: UnreadablePaths.code, message: error.message)
        }
        try await pass(
            facts: InnerCallFacts.facts(of: tool, argumentsJSON: argumentsJSON), operation: operation,
            argumentsJSON: touching)
        if let operation {
            try await passContentReads(of: tool, operation: operation, argumentsJSON: argumentsJSON, caller: caller)
        }
    }

    /// Asks the check about each other read of the content that a call gives:
    /// for each one, the same call with the operation of that read
    /// (``ContentReadingTool``). Thus a rule on a read stops each call that
    /// gives its content, also a call of another operation.
    ///
    /// - Parameters:
    ///   - tool: The tool of the call.
    ///   - operation: The operation of the call.
    ///   - argumentsJSON: The arguments of the call as JSON, with the names of
    ///     the parameters of `operation`.
    ///   - caller: The session that makes the call, or `nil` for none.
    /// - Throws: ``InnerCallDenied`` for the first denied read, and
    ///   `CancellationError` when the run was cancelled during a check.
    func passContentReads(
        of tool: any Tool, operation: OperationDescriptor, argumentsJSON: String, caller: ULID?
    ) async throws {
        guard let reader = ContentReads.tool(in: tool) else {
            return
        }
        for read in reader.contentReads(of: operation, argumentsJSON: argumentsJSON, caller: caller) {
            let name = InnerCallName(
                path: callName.path, tool: callName.tool, op: read.operation.opString,
                identifierField: callName.identifierField)
            try await InnerCallGate(check: check, callName: name, logger: logger)
                .pass(
                    facts: read.facts, operation: read.operation,
                    argumentsJSON: read.argumentsJSON)
        }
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
        // The check allowed the call with the paths of its arguments. It gets the call again with each file that
        // the call reaches (`ReadReach`).
        ReadReach.answer(with: question(about: call))
    }

    /// The second question about a call that the check allowed: the same
    /// call, with the files that it reached in its arguments
    /// (``ReadReach/pathsKey``).
    ///
    /// - Parameter call: The call.
    /// - Returns: The question, which throws ``InnerCallDenied`` when the
    ///   check denies the read.
    func question(about call: InnerCall) -> ReadQuestions.Question {
        { paths in try await ask(call.reading(paths)) }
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

/// The files that a call of a binding of a snippet touches (``TouchedPaths``): of a verb of a file tool, and of a
/// document of the `graphql` tool over a file group.
enum InnerCallPaths {
    /// The files of one call.
    ///
    /// - Parameters:
    ///   - tool: The tool of the call.
    ///   - operation: The operation of the call, or `nil`.
    ///   - argumentsJSON: The arguments of the call as JSON.
    /// - Returns: The absolute paths, or none for a call of no file tool.
    /// - Throws: ``UnreadablePaths`` for a patch that cannot be read, and for a document whose arguments the engine
    ///   cannot give.
    static func paths(
        of tool: any Tool, operation: OperationDescriptor?, argumentsJSON: String
    ) async throws(UnreadablePaths) -> [String] {
        let arguments = ArgumentsObject.object(of: argumentsJSON)
        if let files = tool as? any FileTouching {
            return try TouchedPaths.paths(
                ofArguments: arguments, removing: tool is Delete || tool is RemoveDirectory,
                using: files.touchedPathGuard)
        }
        if let verb = tool as? OperationVerbTool, let files = verb.parent as? any FileTouching {
            return try TouchedPaths.paths(
                ofArguments: arguments, removing: operation?.opString == TrashFile.opString,
                using: files.touchedPathGuard)
        }
        // The arguments as the tool decodes them: variables that are not an object get the answer of the tool.
        guard let unified = tool as? UnifiedGraphQLTool,
            let content = try? GeneratedContent(json: argumentsJSON),
            let call = try? GraphQLArguments(content), call.variablesError == nil,
            let schema = unified.composedSchema
        else {
            return []
        }
        return try await TouchedPaths.paths(
            ofDocument: call.query, variables: call.variables, operationName: call.operationName, schema: schema,
            rules: unified.composedEndpoint?.nameRules ?? .standard, groups: unified.fileGuards)
    }

    /// The guard of each group that touches files, by the name of the group.
    ///
    /// - Parameter groups: The groups.
    /// - Returns: The guards.
    static func guards(of groups: [GraphQLCatalogGroup]) -> [String: PathGuard] {
        Dictionary(
            groups.compactMap { group in
                (group.endpoint(nil) as? any FileTouching).map { (group.name, $0.touchedPathGuard) }
            }, uniquingKeysWith: { first, _ in first })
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
    /// - Parameters:
    ///   - tool: The tool of the call.
    ///   - argumentsJSON: The arguments of the call as JSON, which a GraphQL
    ///     tool reads for its document.
    /// - Returns: The facts: the table of the built-in verbs, the operation of
    ///   a tool of one operation (a verb of an operation tool, or a
    ///   `SingleOperationTool` of the host), the facts of a GraphQL document,
    ///   else ``unknown``.
    ///
    /// A tool of an MCP server has ``unknown``, whatever its hints say. A hint
    /// (`readOnlyHint`, `destructiveHint`, `openWorldHint`) is the claim of
    /// the server, which is the thing that the rules check, so a hint never
    /// removes a fact (the rule gate fails closed, the decision of the user,
    /// 2026-12-07). A tool inside a wrapper has ``unknown`` too: the wrapper
    /// can do more than the tool beneath it.
    static func facts(of tool: any Tool, argumentsJSON: String) -> [OperationFact] {
        if let builtIn = builtInFacts(of: tool) {
            return builtIn
        }
        switch tool {
        case let single as any SingleOperationTool:
            return facts(of: single.operation)
        case let graphQL as GraphQLTool:
            return graphQLFacts(of: argumentsJSON) { arguments in
                let facts = Set(graphQL.graphQLEndpoints.flatMap { GraphQLQueryFacts.facts(of: arguments, on: $0) })
                return OperationFact.allCases.filter(facts.contains)
            }
        case let unified as UnifiedGraphQLTool:
            return graphQLFacts(of: argumentsJSON) { arguments in
                unified.composedEndpoint.map { GraphQLQueryFacts.facts(of: arguments, on: $0) } ?? unknown
            }
        default:
            return unknown
        }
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

    /// The facts of each built-in verb of this package, by the type of the
    /// verb: one table, so that a test can check that each built-in verb has
    /// its facts (`InnerCallCheckTests`).
    ///
    /// A verb whose answer shows data has `read`, also when it changes
    /// something: the lines of a written, edited or patched file, the count of
    /// the files of a removed folder, the files of a snapshot. A web verb has
    /// `send`, because the text of the model goes out with it: the query of a
    /// search, and the url of a fetch.
    static let builtInFactsTable: [ObjectIdentifier: [OperationFact]] = {
        let read: [any Tool.Type] = [
            Read.self, List.self, Glob.self, Grep.self, Log.self, Branches.self, Blame.self, Show.self, Changes.self,
            Commit.self, Status.self, Diff.self, GetLines.self, GrepHistory.self, Variables.self, OperatingSystem.self,
            Now.self, ListSnapshots.self, SearchToolsTool.self,
        ]
        let change: [any Tool.Type] = [MakeDirectory.self]
        let readAndChange: [any Tool.Type] = [Write.self, Edit.self, TakeSnapshot.self]
        let delete: [any Tool.Type] = [Delete.self]
        let readAndDelete: [any Tool.Type] = [Patch.self, RemoveDirectory.self, RollbackSnapshot.self]
        let web: [any Tool.Type] = [Fetch.self, Search.self]
        let groups: [([any Tool.Type], [OperationFact])] = [
            (read, [.read]), (change, [.change]), (readAndChange, [.read, .change]), (delete, [.change, .delete]),
            (readAndDelete, [.read, .change, .delete]), (web, [.read, .network, .send]), ([Execute.self], shellFacts),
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

    /// The facts of a call of a GraphQL tool: the facts of its queries
    /// (``GraphQLQueryFacts``) for a document with only queries, else
    /// ``unknown``. A document that is not only queries, that does not parse,
    /// or that is over a limit (``GraphQLDocumentLimits``, then it is not
    /// parsed) has each fact. So have arguments that cannot be read
    /// (``JSONTextCheck``).
    ///
    /// - Parameters:
    ///   - argumentsJSON: The arguments of the call as JSON.
    ///   - queryFacts: Gives the facts of a call whose document holds only
    ///     queries.
    /// - Returns: The facts.
    static func graphQLFacts(
        of argumentsJSON: String, queryFacts: (GraphQLArguments) -> [OperationFact]
    ) -> [OperationFact] {
        guard JSONTextCheck.refusal(ofJSONText: argumentsJSON) == nil,
            let content = try? GeneratedContent(json: argumentsJSON),
            GraphQLDocumentLimits.refusal(ofArguments: content) == nil,
            let arguments = try? GraphQLArguments(content),
            let parsed = try? GraphQLDocumentLimits.parse(arguments.query)
        else {
            return unknown
        }
        let operations = parsed.definitions.compactMap { $0 as? OperationDefinition }
        let onlyQueries = !operations.isEmpty && operations.allSatisfy { $0.operation == .query }
        return onlyQueries ? queryFacts(arguments) : unknown
    }
}
