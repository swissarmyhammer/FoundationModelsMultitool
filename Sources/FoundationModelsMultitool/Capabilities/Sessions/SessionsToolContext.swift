// `SessionsToolContext` — the shared context of the operations of the
// `sessions` tool.
//
// session.md section 8: `SessionsToolContext` holds `any SessionDirectory`.
// Each operation reads the directory through it, and reads the caller
// session from `ToolContext.current` at the start of its call.

import FoundationModelsExtras
import ULID

/// The shared context of the operations of ``SessionsTool``.
struct SessionsToolContext: Sendable {
    /// The session directory that each operation reads.
    let directory: any SessionDirectory

    /// The exporter of the transcripts of the sessions, or `nil` when the
    /// host gave none: `export session` then gives a corrective (D202 (g)).
    let exporter: (any SessionTranscriptExporter)?

    /// The searcher of the transcripts of the sessions, or `nil` when the
    /// host gave none: `search sessions` then gives a corrective (D207 (g)).
    let searcher: (any SessionQuerySearcher)?

    /// The sharer of the sessions, or `nil` when the host gave none: the
    /// share operations then give a corrective (D208 (k)).
    let sharer: (any SessionSharer)?

    /// The host of the external sessions: the sessions of other agents in
    /// the index of the host, or `nil` when the host gave none. The
    /// external session operations then give a corrective (D212).
    let externalSessionHost: (any ExternalSessionHost)?

    /// The source of the messages of the transcripts, or `nil` when the host
    /// gave none: `read session` then gives a corrective.
    let messageSource: (any SessionTranscriptMessageSource)?

    /// The host of the reasoning effort of the sessions, or `nil` when the host
    /// gave none: `edit session` with a `reasoningEffort` then gives a
    /// corrective, and `show session` gives no line of the effort.
    let reasoningEffortHost: (any SessionReasoningEffortHost)?

    /// Makes the context.
    ///
    /// - Parameters:
    ///   - directory: The session directory that each operation reads.
    ///   - exporter: The exporter of the transcripts, or `nil` for none. The
    ///     mutations of the `sessions` endpoint export nothing, and give
    ///     none.
    ///   - searcher: The searcher of the transcripts, or `nil` for none. The
    ///     mutations of the `sessions` endpoint search nothing, and give
    ///     none.
    ///   - sharer: The sharer of the sessions, or `nil` for none. The
    ///     mutations of the `sessions` endpoint that change no share give
    ///     none.
    ///   - externalSessionHost: The host of the external sessions, or `nil`
    ///     for none. The mutations of the `sessions` endpoint that continue
    ///     no external session give none.
    ///   - messageSource: The source of the messages of the transcripts, or
    ///     `nil` for none. The mutations of the `sessions` endpoint read no
    ///     message through this context, and give none.
    ///   - reasoningEffortHost: The host of the reasoning effort, or `nil` for
    ///     none.
    init(
        directory: any SessionDirectory, exporter: (any SessionTranscriptExporter)? = nil,
        searcher: (any SessionQuerySearcher)? = nil, sharer: (any SessionSharer)? = nil,
        externalSessionHost: (any ExternalSessionHost)? = nil,
        messageSource: (any SessionTranscriptMessageSource)? = nil,
        reasoningEffortHost: (any SessionReasoningEffortHost)? = nil
    ) {
        self.directory = directory
        self.exporter = exporter
        self.searcher = searcher
        self.sharer = sharer
        self.externalSessionHost = externalSessionHost
        self.messageSource = messageSource
        self.reasoningEffortHost = reasoningEffortHost
    }

    /// The sessions of the directory as the tool sees them: through the
    /// visibility rule that the `sessions` endpoint applies too, with no
    /// viewer, because the agent of the session sees each session (EXTRAS-9
    /// rule 4).
    var sessions: SessionsVisibility {
        SessionsVisibility(directory: directory, viewer: nil)
    }

    /// The session of the current call, or `nil` for a call with no
    /// `ToolContext` (outside a Router session). A call with no caller can
    /// only read the directory (session.md section 8.2).
    var callerID: ULID? {
        Self.callerSession(of: nil)
    }

    /// The caller session: the session of the current call for a call with no
    /// viewer. A client has no session of its own, so a call with a viewer has
    /// none. This is the only read of the caller session: ``callerID`` and the
    /// resolvers of the endpoint go through it.
    ///
    /// - Parameter viewer: The viewer of the call, or `nil` for the agent.
    /// - Returns: The caller session, or `nil`.
    static func callerSession(of viewer: GraphQLViewer?) -> ULID? {
        viewer == nil ? ToolContext.current?.sessionID : nil
    }

    /// The caller session of an operation that acts for it.
    ///
    /// - Parameter opString: The op string of the operation, for the
    ///   corrective of a call with no caller session.
    /// - Returns: The caller session.
    /// - Throws: ``SessionsRefusal`` for a call with no caller session.
    func callerID(for opString: String) throws(SessionsRefusal) -> ULID {
        guard let callerID else {
            throw SessionsRefusal(.missingCaller, SessionsToolText.noCallerSession(opString))
        }
        return callerID
    }

    /// Runs the work of an operation that acts for the caller session, and
    /// turns each error into a corrective.
    ///
    /// - Parameters:
    ///   - opString: The op string of the operation, for the corrective of a
    ///     call with no caller session.
    ///   - body: The work, given the caller id.
    /// - Returns: What `body` gave, a corrective for a call with no caller
    ///   session, or the corrective of the error that `body` threw.
    func answer(asCallerOf opString: String, _ body: (ULID) async throws -> String) async -> String {
        do {
            return try await body(try callerID(for: opString))
        } catch {
            return SessionsToolText.corrective(for: error)
        }
    }

    /// The session id that the `id` of an operation names, or the caller
    /// session for a call with no `id`.
    ///
    /// - Parameters:
    ///   - text: The `id` as written, or `nil`.
    ///   - callerID: The caller session.
    ///   - scope: The sessions that a short id and a slug look at. The default
    ///     is the sessions that are not in the Trash.
    /// - Returns: The session id.
    /// - Throws: What ``SessionsVisibility/sessionID(referencedBy:callerID:scope:)``
    ///   throws.
    func sessionID(
        referencedBy text: String?, defaultingTo callerID: ULID, scope: SessionsReferenceScope = .outsideTrash
    ) async throws -> ULID {
        guard let text else {
            return callerID
        }
        return try await sessions.sessionID(referencedBy: text, callerID: callerID, scope: scope)
    }

    /// The summary of the session `id`, which must exist.
    ///
    /// - Parameter id: The session id.
    /// - Returns: The summary.
    /// - Throws: `SessionDirectoryError.unknownSession` when no session has
    ///   the id, and each error of `summary(of:)`.
    func existingSummary(of id: ULID) async throws -> SessionSummary {
        guard let summary = try await sessions.summary(of: id) else {
            throw SessionDirectoryError.unknownSession(id)
        }
        return summary
    }
}
