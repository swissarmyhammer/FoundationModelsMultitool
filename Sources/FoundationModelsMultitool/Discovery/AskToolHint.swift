import Foundation

/// Builds the repair hint of a snippet that reached for the `ask` tool in a
/// run that has no user to ask.
///
/// A host mounts the `ask` tool only when a person is present (see
/// ``AskTool``). Multitool keeps the run-time rule of the user presence
/// (``MultiTool/asksUser(_:)``) only for this hint: a `tools.ask` call in a
/// headless run gets ``noUserPresentHint``, and not the unknown-tool hint,
/// which would tell the model to search for a tool that no search can find.
enum AskToolHint {
    /// The hint of a `tools.ask` call in a run that has no user to ask.
    static let noUserPresentHint = "tools.\(AskTool.toolName) is not available: no user is present in this session"

    /// The hint of a `tools.ask` call in a run that has no user to ask, or
    /// `nil`.
    ///
    /// - Parameters:
    ///   - message: the message text of the thrown JS exception.
    ///   - asksUser: tells if a user can answer a question in this run.
    /// - Returns: ``noUserPresentHint`` when `asksUser` is `false` and
    ///   `message` names a `tools.ask` path; else `nil`.
    static func headless(message: String, asksUser: Bool) -> String? {
        guard !asksUser, UnknownToolHint.referencedToolPaths(in: message).contains(where: isAskPath) else {
            return nil
        }
        return noUserPresentHint
    }

    /// Tells if a verb path is under the `ask` tool.
    ///
    /// - Parameter path: a `tools.*` path, without its `tools.` prefix.
    /// - Returns: `true` for `ask` and for each `ask.<verb>`.
    private static func isAskPath(_ path: String) -> Bool {
        path == AskTool.toolName || path.hasPrefix("\(AskTool.toolName).")
    }
}
