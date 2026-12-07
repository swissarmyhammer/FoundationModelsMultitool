// `ShellOutputFolder` — the name of the folder of one `ShellState`.
//
// The name is `<pid>-<start seconds>-<start microseconds>-<session UUID>`. The
// first three parts are the `ProcessIdentity` of the process, thus a person who
// removes the files by hand can see which process made a folder.

import Foundation

/// The folder name of the command output of one `ShellState`.
enum ShellOutputFolder {

    /// The separator of the parts of a name.
    private static let separator: Character = "-"

    /// The name of the folder of one state.
    ///
    /// - Parameters:
    ///   - sessionID: The session UUID of the state.
    ///   - owner: The process of the state, or `nil` when the kernel does not
    ///     give it. The name then has only the session UUID.
    /// - Returns: The name.
    static func name(sessionID: String, owner: ProcessIdentity?) -> String {
        guard let owner else { return sessionID }
        return ["\(owner.pid)", "\(owner.startSeconds)", "\(owner.startMicroseconds)", sessionID]
            .joined(separator: String(separator))
    }
}
