// The reasoning effort of a session in the `sessions` tool and in the `sessions` GraphQL endpoint (task
// `^mnrxp2k`): the one read and the one set of the host (``SessionReasoningEffortHost``), and the recorder that
// puts each set into the change feed of the endpoint.
//
// The host owns the value. This code keeps no copy of it: the `reasoningEffort` field of a session reads the host
// on each call, and `edit session` and `updateSession` set it through the host.

import Graphiti
import ULID

// MARK: - The recording host

/// The host that the `sessions` endpoint keeps: it calls the host of the app, and records one `changed` entry of
/// the session in the change log after each set that succeeds.
///
/// A set that fails records nothing, and a read records nothing. The directory sends no event for a change that
/// only the host knows, so this is the one place that puts a change of the effort into the feed.
struct SessionsGraphRecordingReasoningEffortHost: SessionReasoningEffortHost {
    /// The host of the app.
    let base: any SessionReasoningEffortHost

    /// The recorder of the change log of the endpoint.
    let recorder: SessionsGraphChangeRecorder

    /// The reasoning effort of a session, from the host of the app.
    ///
    /// - Parameter session: The id of the session.
    /// - Returns: The effort, or `nil`.
    /// - Throws: What the host throws.
    func reasoningEffort(of session: ULID) async throws -> String? {
        try await base.reasoningEffort(of: session)
    }

    /// Sets the effort with the host of the app, and records the change.
    ///
    /// - Parameters:
    ///   - effort: The effort of the call.
    ///   - session: The id of the session.
    /// - Returns: The value that the host stored.
    /// - Throws: What the host throws. Then the step records nothing.
    func setReasoningEffort(_ effort: String, of session: ULID) async throws -> String {
        let stored = try await base.setReasoningEffort(effort, of: session)
        await recorder.record(.changed, of: session)
        return stored
    }
}

// MARK: - The steps

extension SessionsToolContext {
    /// The host of the reasoning effort, for an edit that sets it.
    ///
    /// - Parameter host: The host of the app, or `nil`.
    /// - Returns: The host.
    /// - Throws: ``SessionsRefusal`` with the code `REASONING_EFFORT_UNAVAILABLE` when `host` is `nil`.
    static func requiredReasoningEffortHost(
        _ host: (any SessionReasoningEffortHost)?
    ) throws(SessionsRefusal) -> any SessionReasoningEffortHost {
        guard let host else {
            throw SessionsRefusal(.reasoningEffortUnavailable, SessionsToolText.noReasoningEffortHost)
        }
        return host
    }

    /// The reasoning effort of a session now: the one read of `show session` and of the `reasoningEffort` field of
    /// a session.
    ///
    /// - Parameters:
    ///   - target: The session.
    ///   - host: The host of the app, or `nil` for none.
    /// - Returns: The effort, or `nil` when the session has none or the app gives no host.
    /// - Throws: ``SessionsRefusal`` with the code `REASONING_EFFORT_FAILED` when the host fails.
    static func currentReasoningEffort(
        of target: ULID, from host: (any SessionReasoningEffortHost)?
    ) async throws(SessionsRefusal) -> String? {
        guard let host else {
            return nil
        }
        do {
            return try await host.reasoningEffort(of: target)
        } catch {
            throw SessionsRefusal(
                .reasoningEffortFailed, SessionsToolText.reasoningEffortReadFailed(target, error: error))
        }
    }

    /// Sets the reasoning effort of a session with the host: the one set step of `edit session` and of the
    /// mutation `updateSession`.
    ///
    /// - Parameters:
    ///   - effort: The effort of the call.
    ///   - target: The session.
    ///   - host: The host of the app.
    /// - Returns: The value that the host stored.
    /// - Throws: ``SessionsRefusal`` with the code `REASONING_EFFORT_FAILED` when the host refuses the value or
    ///   fails.
    static func setReasoningEffort(
        _ effort: String, of target: ULID, with host: any SessionReasoningEffortHost
    ) async throws(SessionsRefusal) -> String {
        do {
            return try await host.setReasoningEffort(effort, of: target)
        } catch {
            throw SessionsRefusal(
                .reasoningEffortFailed, SessionsToolText.reasoningEffortSetFailed(target, error: error))
        }
    }
}

// MARK: - The field of a session

extension SessionsGraphSession {
    /// Resolves `Session.reasoningEffort`: the effort of this session, read from the reasoning effort host of the
    /// endpoint on each call.
    ///
    /// - Parameters:
    ///   - context: The context of the call, which gives the host.
    ///   - arguments: No argument.
    /// - Returns: The effort, or `nil` when the session has none or the endpoint has no host.
    /// - Throws: ``SessionsRefusal`` with the code `REASONING_EFFORT_FAILED` when the host fails.
    func reasoningEffort(context: SessionsGraphContext, arguments _: NoArguments) async throws -> String? {
        try await SessionsToolContext.currentReasoningEffort(of: sessionID, from: context.reasoningEffortHost)
    }
}
