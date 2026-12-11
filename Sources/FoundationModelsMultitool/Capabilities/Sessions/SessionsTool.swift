// `SessionsTool` — the `sessions` tool: the operations that find, check,
// read, message, start, tag, rename, trash, restore, fork, export, search, share
// and import the sessions of the server, and that list, count, read and continue
// the sessions of other agents and rebuild their index
// through a `SessionDirectory` (session.md sections 8 and 14, MT-2 and MT-9).
//
// The tool has the shape of the `agents` tool of FoundationModelsAgents: a
// public struct that holds an `OperationTool` of its operations. A host gives
// the same instance as a top-level tool of the session and to
// `MultiTool.Builder.withSessions(_:)`, which mounts each operation as
// `tools.sessions.<verb>` (D76).

import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations

/// The `sessions` tool: find the sessions of the server, check one of them,
/// read its transcript message by message,
/// read the messages that other sessions sent to the caller session, send a
/// message and reply to one, start a new session, edit, tag and untag a
/// session, move a session to the Trash, restore it and empty the Trash, fork
/// a session from here, export a session as Markdown,
/// search the transcripts of the sessions, show, add, edit and remove the
/// share of a session, list, count, read and continue the
/// external sessions of the index of the host: the sessions of other agents,
/// such as Claude Code or Codex, and rebuild the index of one source (D212).
///
/// The operations are ``operations``. Each operation name is a verb and a
/// noun (TestudoApp D250): a change of one field of a session is `edit
/// session` with that field. The model view of the tool is `search
/// sessions`, `read session`, `send message`, `reply message`, `read inbox`
/// and `read external session` (also GraphQL), and `export session` (tool
/// only). In code mode each operation of the model view is a verb of
/// `tools.sessions`, for example `tools.sessions.read` for `read session` and
/// `tools.sessions.readInbox` for `read inbox`. Each other operation is a
/// field of the `sessions` GraphQL group only, which the model reaches
/// through the tool `graphql`. Each answer is plain text, and each error is a corrective
/// text the model reads in the same turn, never a thrown error.
///
/// The caller session is `ToolContext.current?.sessionID`. A call with no
/// `ToolContext` reads the directory, but each operation that acts for the
/// caller — `read inbox`, each message and each change — then gives a
/// corrective.
///
/// **The tool is a value type, and a host copies it** (EXTRAS-9 rule 1): to
/// the top-level tools of a session, to the registry of `runCode`, and to a
/// forked session. Each copy shares the directory, the exporter, the
/// searcher, the sharer, the external session host and the message source that
/// ``init(directory:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)``
/// gets, and the record of the messages that `read inbox` gave, which
/// ``init(directory:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)`` makes one time and `reply message`
/// reads.
///
/// A host with deny rules gives the tool its check with
/// ``checkingContentReads(with:)``, so that a rule on a read stops each direct
/// call that gives the content of that read.
///
/// The tool is also a `GraphQLEndpointTool`: its `graphQLEndpoints` is one
/// endpoint, ``SessionsGraph``, over the same directory (D75). This package
/// reads the group (`graphQLGroups`); a host reads the endpoint, for example
/// the GraphQL tunnel of FoundationModelsACPAgent. The endpoint
/// is made one time for each directory, never for each copy: each copy of
/// the tool, and each tool over the same directory, gives the same instance.
public struct SessionsTool: Tool, OperationDescribing {
    /// The raw payload: an `op` and the fields of one operation.
    public typealias Arguments = GeneratedContent

    /// The answer of the operation, or a corrective text.
    public typealias Output = String

    /// The model-facing name of the tool, and the noun of its verbs in code
    /// mode.
    static let toolName = "sessions"

    /// The operations of the tool, in the order of the schema.
    ///
    /// For a parameter that several operations have, the schema has each
    /// different text with the names of its operations. Thus the guide of an
    /// operation tells only about that operation, and operations with the same
    /// rule use one constant (`SessionsToolText+Parameters.swift`).
    static let operations: [AnyOperation<SessionsToolContext>] = [
        AnyOperation(ListSessions.self),
        AnyOperation(ShowSession.self),
        AnyOperation(ReadSession.self),
        AnyOperation(ReadInbox.self),
        AnyOperation(ReadMessage.self),
        AnyOperation(SendMessage.self),
        AnyOperation(ReplyMessage.self),
        AnyOperation(AddSession.self),
        AnyOperation(EditSession.self),
        AnyOperation(TagSession.self),
        AnyOperation(UntagSession.self),
        AnyOperation(TrashSession.self),
        AnyOperation(RestoreSession.self),
        AnyOperation(EmptyTrash.self),
        AnyOperation(ForkSession.self),
        AnyOperation(ExportSession.self),
        AnyOperation(SearchSessions.self),
        AnyOperation(ShowShare.self),
        AnyOperation(AddShare.self),
        AnyOperation(EditShare.self),
        AnyOperation(RemoveShare.self),
        AnyOperation(ListExternalSessions.self),
        AnyOperation(CountExternalSessions.self),
        AnyOperation(ReadExternalSession.self),
        AnyOperation(ContinueExternalSession.self),
        AnyOperation(RebuildExternalSessionIndex.self),
    ]

    /// The tool that resolves and dispatches each call.
    let operationTool: OperationTool<SessionsToolContext>

    /// The reader of the payload of each call.
    private let payloadReader: SessionsPayloadReader

    /// The `sessions` endpoint of the directory of the tool.
    private let endpoint: SessionsGraph

    /// The check of the host for the reads of content of a direct call, or
    /// `nil` for no check — see ``checkingContentReads(with:)``.
    var contentReadCheck: InnerCallCheck?

    /// Makes the `sessions` tool over `directory`.
    ///
    /// The tool keeps `exporter`, `searcher`, `sharer`, `externalSessionHost`
    /// and `messageSource` with the one endpoint of the directory
    /// (``SessionsGraph/endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)``).
    /// With no exporter, the tool uses the exporter that an earlier tool over
    /// the same directory gave, if the endpoint is still alive. The searcher,
    /// the sharer, the external session host and the message source follow
    /// the same rule. The endpoint lives only while a tool
    /// or a different caller holds it, so a host gives each value to each tool.
    ///
    /// - Parameters:
    ///   - directory: The session directory that each operation reads. The
    ///     Router gives the real one; a test gives an
    ///     `InMemorySessionDirectory`.
    ///   - exporter: The exporter of the transcripts, for `export session`,
    ///     or `nil` when the host cannot export.
    ///   - searcher: The searcher of the transcripts, for `search sessions`,
    ///     or `nil` when the host cannot search.
    ///   - sharer: The sharer of the sessions, for `show share`, `add share`,
    ///     `edit share` and `remove share`, or `nil` when the host cannot
    ///     share.
    ///   - externalSessionHost: The host of the sessions of other agents in
    ///     its index, for `list external sessions`, `read external session`
    ///     and `continue external session`, or `nil` when the host has no
    ///     index (D212).
    ///   - messageSource: The source of the messages of the transcripts, for
    ///     `read session` and the `offset` and the `entry` of `read external session`, or
    ///     `nil` when the host cannot give them.
    ///   - accessSource: Has no effect. Each client sees each session. The
    ///     parameter goes with the external client (step B of "The external
    ///     client goes" in the `docs/SHARED-SURFACES.md` of
    ///     FoundationModelsExtras).
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    public init(
        directory: any SessionDirectory, exporter: (any SessionTranscriptExporter)? = nil,
        searcher: (any SessionQuerySearcher)? = nil, sharer: (any SessionSharer)? = nil,
        externalSessionHost: (any ExternalSessionHost)? = nil,
        messageSource: (any SessionTranscriptMessageSource)? = nil, accessSource _: (any SessionAccessSource)? = nil
    ) throws {
        endpoint = SessionsGraph.endpoint(
            of: directory, exporter: exporter, searcher: searcher, sharer: sharer,
            externalSessionHost: externalSessionHost, messageSource: messageSource)
        operationTool = try Self.makeOperationTool(
            context: SessionsToolContext(
                directory: directory, exporter: endpoint.exporter, searcher: endpoint.searcher,
                sharer: endpoint.sharer,
                externalSessionHost: endpoint.externalSessionHost, messageSource: endpoint.messageSource))
        payloadReader = SessionsPayloadReader(tool: operationTool)
    }

    /// Makes the tool that resolves and dispatches each call of the `sessions`
    /// tool over a context. The tool and the marks of the `sessions` group
    /// (``SessionsGraph/describedMarks()``) make it in the same way, so the
    /// marks read the declarations of the real operations.
    ///
    /// - Parameter context: The context of each operation.
    /// - Returns: The tool.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    static func makeOperationTool(context: SessionsToolContext) throws -> OperationTool<SessionsToolContext> {
        try OperationTool(
            name: toolName,
            description: SessionsToolText.toolDescription,
            context: context,
            operations: operations,
            resolver: OperationResolver(
                nouns: SessionNames.tables,
                defaultOp: SessionNames.defaultOp),
            // Only Extras 8571cd8 and later has this argument: an older Extras, whose schema has false texts, does not
            // compile.
            namesOperationsInTexts: true,
            // The nouns of the tool (a share, an external session, a message) are in one group, `sessions`, so the
            // corrective of a GraphQL-only operation names that group and not the plural of its noun.
            graphQLGroup: toolName)
    }

    /// The model-facing name of the tool: `sessions`.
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

    /// One descriptor for each operation, in tool order. The registry of
    /// `runCode` mounts one verb for each.
    public var operationDescriptors: [OperationDescriptor] {
        operationTool.operationDescriptors
    }

    /// The descriptor of the operation that a call names: the operation of
    /// the op that ``call(arguments:)`` reads (the short form, a verb synonym,
    /// a verb family, a bare verb or an alias of a whole op).
    ///
    /// As for each operation tool of Extras, `show session` with no `id`
    /// gives `show session`, also when the call runs `list sessions`.
    ///
    /// - Parameter arguments: The payload of the model call.
    /// - Returns: The descriptor, or `nil` when the call names no operation,
    ///   or names an operation that is now a field of `edit session`.
    public func operationDescriptor(for arguments: GeneratedContent) -> OperationDescriptor? {
        guard payloadReader.retiredOpCorrective(of: arguments) == nil,
            let opString = payloadReader.namedOpString(of: arguments)
        else {
            return nil
        }
        return operationTool.operationDescriptor(
            for: GeneratedContent(properties: [OperationKeys.opFieldName: opString]))
    }

    /// Resolves `arguments` to one operation and dispatches it.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The plain-text answer of the operation, a corrective
    ///   text, or the denial of a read of content
    ///   (``checkingContentReads(with:)``).
    /// - Throws: The error of `OperationTool.call(arguments:)`, and
    ///   `CancellationError` when the call was cancelled during a check.
    public func call(arguments: GeneratedContent) async throws -> String {
        if let corrective = payloadReader.retiredFormCorrective(of: arguments) {
            return corrective
        }
        let payload = payloadReader.payload(of: arguments)
        if let denial = try await contentReadDenial(of: payload) {
            return denial
        }
        guard let contentReadCheck else {
            return try await answer(to: payload)
        }
        return try await ReadAccess.asking(contentReadCheck) { try await answer(to: payload) }
    }

    /// Runs the operation of a payload.
    ///
    /// - Parameter payload: The payload that the operation tool runs.
    /// - Returns: The plain-text answer of the operation, or a corrective
    ///   text.
    /// - Throws: The error of `OperationTool.call(arguments:)`.
    private func answer(to payload: GeneratedContent) async throws -> String {
        OperationToolAnswer.plainText(of: try await operationTool.call(arguments: payload))
    }

    /// Dispatches one operation for a host, as a `runCode` verb does.
    ///
    /// - Parameter arguments: The payload with the `op` key and the fields of
    ///   one operation.
    /// - Returns: The plain-text answer of the operation, or a corrective
    ///   text.
    /// - Throws: The refusal of `OperationTool.perform(_:)` for a payload
    ///   that names no operation or lacks a required field.
    public func perform(_ arguments: GeneratedContent) async throws -> String {
        if let corrective = payloadReader.retiredFormCorrective(of: arguments) {
            return corrective
        }
        return OperationToolAnswer.plainText(of: try await operationTool.perform(payloadReader.payload(of: arguments)))
    }
}

extension SessionsTool: GraphQLEndpointTool {
    /// One endpoint: the `sessions` endpoint (``SessionsGraph``) over the
    /// directory of the tool. Each copy of the tool, and each tool over the
    /// same directory, gives the same instance.
    public var graphQLEndpoints: [any GraphQLEndpoint] {
        [endpoint]
    }
}

extension SessionsTool: GraphQLCatalogGroupProviding {
    /// The group of the endpoint of the tool (``SessionsGraph/catalogGroup``).
    public var graphQLGroups: [GraphQLCatalogGroup] {
        [endpoint.catalogGroup]
    }
}
