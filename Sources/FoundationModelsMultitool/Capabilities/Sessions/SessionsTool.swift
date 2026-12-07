// `SessionsTool` — the `sessions` tool: the operations that find, check,
// read, message, start, tag, rename, archive, fork, export, search, share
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
/// message and reply to one, start a new session, edit, tag, untag, rename, pin
/// and unpin a session, archive and unarchive a session, fork a session from
/// here, export a session as Markdown, search the transcripts of the
/// sessions, share a session as a link, list, count, read and continue the
/// external sessions of the index of the host: the sessions of other agents,
/// such as Claude Code or Codex, and rebuild the index of one source (D212).
///
/// The operations are `list sessions`, `show session`, `read session`, `read inbox`,
/// `send message`, `reply message`, `add session`, `edit session`, `tag session`,
/// `untag session`, `rename session`, `pin session`, `unpin session`,
/// `remove session`, `archive session`, `unarchive session`, `fork session`,
/// `export session`, `search sessions`, `share session`, `update share`,
/// `stop sharing`, `list external sessions`, `count external sessions`,
/// `read external session`,
/// `continue external session` and `rebuild external session index`. In
/// code mode each one is a verb
/// of `tools.sessions`: `listSessions`, `showSession`, `readSession`, `readInbox`,
/// `sendMessage`, `replyMessage`, `addSession`, `editSession`, `tagSession`,
/// `untagSession`, `renameSession`, `pinSession`, `unpinSession`,
/// `removeSession`, `archiveSession`, `unarchiveSession`, `forkSession`, `exportSession`,
/// `searchSessions`, `shareSession`, `updateShare`, `stopSharing`,
/// `listExternalSessions`, `countExternalSessions`, `readExternalSession`,
/// `continueExternalSession` and `rebuildExternalSessionIndex`. Each
/// answer is
/// plain text, and each error is a corrective text the model reads in the
/// same turn, never a thrown error.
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
/// The tool is also a `GraphQLEndpointTool`: its `graphQLEndpoints` is one
/// endpoint, ``SessionsGraph``, over the same directory (D75). The endpoint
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
        AnyOperation(SendMessage.self),
        AnyOperation(ReplyMessage.self),
        AnyOperation(AddSession.self),
        AnyOperation(EditSession.self),
        AnyOperation(TagSession.self),
        AnyOperation(UntagSession.self),
        AnyOperation(RenameSession.self),
        AnyOperation(PinSession.self),
        AnyOperation(UnpinSession.self),
        AnyOperation(RemoveSession.self),
        AnyOperation(ArchiveSession.self),
        AnyOperation(UnarchiveSession.self),
        AnyOperation(ForkSession.self),
        AnyOperation(ExportSession.self),
        AnyOperation(SearchSessions.self),
        AnyOperation(ShareSession.self),
        AnyOperation(UpdateShare.self),
        AnyOperation(StopSharing.self),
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

    /// Makes the `sessions` tool over `directory`.
    ///
    /// The tool keeps `exporter`, `searcher`, `sharer`, `externalSessionHost`,
    /// `messageSource` and `accessSource` with the one endpoint of the directory
    /// (``SessionsGraph/endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)``).
    /// With no exporter, the tool uses the exporter that an earlier tool over
    /// the same directory gave, if the endpoint is still alive. The searcher,
    /// the sharer, the external session host, the message source and the
    /// access source follow the same rule. The endpoint lives only while a tool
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
    ///   - sharer: The sharer of the sessions, for `share session`,
    ///     `update share` and `stop sharing`, or `nil` when the host cannot
    ///     share.
    ///   - externalSessionHost: The host of the sessions of other agents in
    ///     its index, for `list external sessions`, `read external session`
    ///     and `continue external session`, or `nil` when the host has no
    ///     index (D212).
    ///   - messageSource: The source of the messages of the transcripts, for
    ///     `read session` and the `offset` and the `entry` of `read external session`, or
    ///     `nil` when the host cannot give them.
    ///   - accessSource: Gives the sessions of an external client at each
    ///     event of a subscription of the endpoint, or `nil` when a
    ///     subscription keeps the sessions of its start.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations cannot be fused.
    public init(
        directory: any SessionDirectory, exporter: (any SessionTranscriptExporter)? = nil,
        searcher: (any SessionTranscriptSearcher)? = nil, sharer: (any SessionSharer)? = nil,
        externalSessionHost: (any ExternalSessionHost)? = nil,
        messageSource: (any SessionTranscriptMessageSource)? = nil, accessSource: (any SessionAccessSource)? = nil
    ) throws {
        endpoint = SessionsGraph.endpoint(
            of: directory, exporter: exporter, searcher: searcher, sharer: sharer,
            externalSessionHost: externalSessionHost, messageSource: messageSource,
            accessSource: accessSource)
        operationTool = try OperationTool(
            name: Self.toolName,
            description: SessionsToolText.toolDescription,
            context: SessionsToolContext(
                directory: directory, exporter: endpoint.exporter, searcher: endpoint.searcher,
                sharer: endpoint.sharer,
                externalSessionHost: endpoint.externalSessionHost, messageSource: endpoint.messageSource),
            operations: Self.operations,
            resolver: OperationResolver(
                nouns: SessionNames.tables, verbAliases: SessionNames.toolVerbAliases,
                defaultOp: SessionNames.defaultOp),
            // Only Extras 8571cd8 and later has this argument: an older Extras, whose schema has false texts, does not
            // compile.
            namesOperationsInTexts: true)
        payloadReader = SessionsPayloadReader(tool: operationTool)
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

    /// Resolves `arguments` to one operation and dispatches it.
    ///
    /// - Parameter arguments: The payload of the model.
    /// - Returns: The plain-text answer of the operation, or a corrective
    ///   text.
    /// - Throws: The error of `OperationTool.call(arguments:)`.
    public func call(arguments: GeneratedContent) async throws -> String {
        Self.plainText(of: try await operationTool.call(arguments: payloadReader.payload(of: arguments)))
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
        Self.plainText(of: try await operationTool.perform(payloadReader.payload(of: arguments)))
    }

    /// The plain text of an answer of the operation tool.
    ///
    /// The operation tool encodes the text of each operation as a JSON
    /// string. A refusal of its resolver is plain text already, and stays as
    /// it is.
    ///
    /// - Parameter answer: The answer of the operation tool.
    /// - Returns: The plain text.
    private static func plainText(of answer: String) -> String {
        (try? JSONDecoder().decode(String.self, from: Data(answer.utf8))) ?? answer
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
