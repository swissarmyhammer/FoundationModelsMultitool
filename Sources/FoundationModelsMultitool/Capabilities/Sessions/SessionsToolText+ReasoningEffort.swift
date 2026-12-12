// The text of the reasoning effort of a session in the `sessions` tool: the answer of a set, the line of
// `show session` and the correctives (task `^mnrxp2k`).

import Foundation
import ULID

extension SessionsToolText {
    /// The name of the parameter of `edit session` that sets the reasoning effort.
    static let reasoningEffortParameter = "reasoningEffort"

    /// The corrective of an edit with a `reasoningEffort` on a server whose host gives no host of the effort.
    static let noReasoningEffortHost = """
        This server cannot set the reasoning effort of a session: its host gives no reasoning effort host. Nothing \
        changed.
        """

    /// The answer of a change of the reasoning effort: the value that the host stored.
    ///
    /// - Parameters:
    ///   - id: The session.
    ///   - stored: The value that the host stored, which can differ from the value of the call.
    /// - Returns: The answer.
    static func reasoningEffortSet(of id: ULID, stored: String) -> String {
        singleLine("Session \(id.ulidString) has the reasoning effort \(word: stored).")
    }

    /// The line of `show session` for the reasoning effort, or `nil` when the server gives none.
    ///
    /// - Parameter effort: The effort from the host, or `nil` when the server has no host of it.
    /// - Returns: The line.
    static func reasoningEffortLine(_ effort: String?) -> String? {
        effort.map { singleLine("Reasoning effort: \(word: $0)") }
    }

    /// The corrective of a host that refused a set of the reasoning effort.
    ///
    /// - Parameters:
    ///   - id: The session.
    ///   - error: The error of the host.
    /// - Returns: The corrective.
    static func reasoningEffortSetFailed(_ id: ULID, error: any Error) -> String {
        singleLine(
            """
            The host did not set the reasoning effort of session \(id): \(error: error). \(notChangedSentence)
            """)
    }

    /// The corrective of a host that failed to read the reasoning effort.
    ///
    /// - Parameters:
    ///   - id: The session.
    ///   - error: The error of the host.
    /// - Returns: The corrective.
    static func reasoningEffortReadFailed(_ id: ULID, error: any Error) -> String {
        singleLine(
            "The host did not read the reasoning effort of session \(id): \(error: error). Try the call again.")
    }
}
