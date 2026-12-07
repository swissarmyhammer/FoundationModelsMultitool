// `ShellOutputFolder` — the name of the folder of one `ShellState`, and the
// sweep of the folders that a crashed process left.
//
// The name is `<pid>-<start seconds>-<start microseconds>-<session UUID>`. The
// first three parts are the `ProcessIdentity` of the process, thus a pid that
// the kernel gave again does not look like the owner.

import Foundation

/// The folder name of the command output of one `ShellState`.
enum ShellOutputFolder {

    /// The separator of the parts of a name.
    private static let separator: Character = "-"

    /// The count of the parts before the session UUID.
    private static let ownerPartCount = 3

    /// The name of the folder of one state.
    ///
    /// - Parameters:
    ///   - sessionID: The session UUID of the state.
    ///   - owner: The process of the state, or `nil` when the kernel does not
    ///     give it. The name then has no owner, thus no sweep removes the
    ///     folder: a made-up owner would look like a dead one.
    /// - Returns: The name.
    static func name(sessionID: String, owner: ProcessIdentity?) -> String {
        guard let owner else { return sessionID }
        return ["\(owner.pid)", "\(owner.startSeconds)", "\(owner.startMicroseconds)", sessionID]
            .joined(separator: String(separator))
    }

    /// The process that a folder name gives.
    ///
    /// - Parameter name: The name of a folder.
    /// - Returns: The process, or `nil` when the name is not from
    ///   ``name(sessionID:owner:)`` or has no owner.
    static func owner(ofName name: String) -> ProcessIdentity? {
        var parts = name.split(
            separator: separator, maxSplits: ownerPartCount, omittingEmptySubsequences: false)[...]
        guard let pid = parts.popFirst().flatMap({ Int32($0) }),
            let seconds = parts.popFirst().flatMap({ Int64($0) }),
            let microseconds = parts.popFirst().flatMap({ Int64($0) }),
            let session = parts.popFirst(), UUID(uuidString: String(session)) != nil
        else { return nil }
        return ProcessIdentity(pid: pid, startSeconds: seconds, startMicroseconds: microseconds)
    }

    /// Removes each folder in `parent` whose process is not alive. A folder
    /// with a different name stays.
    ///
    /// - Parameter parent: The `output` folder of the default store directory.
    ///   Never a folder that the host gives: the host removes its own output.
    static func removeLeftovers(in parent: URL) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: parent.path)) ?? []
        for name in names {
            guard let owner = owner(ofName: name), !owner.isAlive else { continue }
            try? FileManager.default.removeItem(at: parent.appendingPathComponent(name, isDirectory: true))
        }
    }
}
