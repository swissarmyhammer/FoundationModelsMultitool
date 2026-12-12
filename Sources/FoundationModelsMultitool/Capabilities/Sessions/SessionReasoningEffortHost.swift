// `SessionReasoningEffortHost` — the reasoning effort of a session, which the
// host owns (task `^mnrxp2k`).
//
// This package does not own the session record, and it does not link
// FoundationModelsACPAgent, which holds the effort of a session and tells the
// owner of the session about a change (`config_option_update`). Thus the host
// gives the effort through this one protocol: the field `reasoningEffort` of a
// session reads it, and the field `reasoningEffort` of `edit session` and of
// `updateSession` sets it. The package keeps no copy of the value, because a
// copy goes stale.

import ULID

/// Reads and sets the reasoning effort of a session. The host owns the value,
/// its check, its store and the notice to the owner of the session.
///
/// A host gives one to ``SessionsTool/init(directory:exporter:searcher:sharer:externalSessionHost:messageSource:reasoningEffortHost:)``
/// and to ``SessionsGraph/endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:reasoningEffortHost:)``.
/// With no host, the field `reasoningEffort` of a session is `null`, and an
/// edit that gives a `reasoningEffort` is refused with the code
/// `REASONING_EFFORT_UNAVAILABLE`.
public protocol SessionReasoningEffortHost: Sendable {
    /// The reasoning effort of a session now.
    ///
    /// - Parameter session: The id of the session.
    /// - Returns: The effort, or `nil` when the session has none.
    /// - Throws: An error when the host cannot read the effort.
    func reasoningEffort(of session: ULID) async throws -> String?

    /// Sets the reasoning effort of a session. The host checks the value,
    /// stores it, and tells the owner of the session.
    ///
    /// - Parameters:
    ///   - effort: The effort that the call gives.
    ///   - session: The id of the session.
    /// - Returns: The value that the host stored. The host can normalize the
    ///   value, so the answer of the call gives this value and not `effort`.
    /// - Throws: An error when the host refuses the value or cannot store it.
    ///   Then nothing changed.
    func setReasoningEffort(_ effort: String, of session: ULID) async throws -> String
}
