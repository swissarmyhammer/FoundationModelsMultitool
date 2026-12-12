// `UserFolder` — the folders that the capabilities keep their files in.
//
// The shell keeps the output of each command in `.shell`, and the web
// capability keeps each page file in `.web/<session id>`. Both are in the
// temporary folder of the user. The shell follows "Keep everything": no code
// removes its files. The pages of the web go away with their session
// (`WebSessionFolder`). Only the user can use a folder that a capability makes
// for them.

import Foundation

/// The place and the permissions of the folders that the capabilities keep
/// their files in.
enum UserFolder {
    /// The permissions of a folder that a capability makes for its files:
    /// only the user can use it.
    static let privateMode = 0o700

    /// A folder in the temporary folder of the user.
    ///
    /// - Parameter name: The name of the folder, for example `.shell`.
    /// - Returns: The URL of the folder. The folder is not made here.
    static func inTemporaryFolder(named name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
    }

    /// Makes a folder and each folder above it that is not there, with
    /// ``privateMode``.
    ///
    /// - Parameter folder: The folder to make.
    /// - Throws: When the system cannot make the folder.
    static func makePrivate(_ folder: URL) throws {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: privateMode])
    }
}
