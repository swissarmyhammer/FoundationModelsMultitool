// `UserFolder` — the folders that the capabilities keep their files in.
//
// The shell keeps the output of each command in `.shell`, and the web
// capability keeps each page file in `.web/<session id>`. Both are in the
// temporary folder of the user. The shell follows "Keep everything": no code
// removes its files. The pages of the web go away with their session
// (`WebSessionFolder`). The folders are made with the default mode: the OS
// protects the files of the user.

import Foundation

/// The place of the folders that the capabilities keep their files in.
enum UserFolder {
    /// A folder in the temporary folder of the user.
    ///
    /// - Parameter name: The name of the folder, for example `.shell`.
    /// - Returns: The URL of the folder. The folder is not made here.
    static func inTemporaryFolder(named name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(name, isDirectory: true)
    }

    /// Makes a folder and each folder above it that is not there, with the
    /// default mode.
    ///
    /// - Parameter folder: The folder to make.
    /// - Throws: When the system cannot make the folder.
    static func make(_ folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
}
