// `DeniedPathsFixture` — a session folder with the denied paths of a host:
// one denied file beside its open neighbor, one denied folder, and one open
// file. The suites of the denied paths (`FilesDeniedPathsTests`,
// `FilesGraphDeniedPathsTests`) share it.
//
// The source request: ACPAgent keeps `secrets/addresses.json` in its local
// home, and the files capability must not read or write it.

import Foundation
import Testing

@testable import FoundationModelsMultitool

/// A session folder that holds a denied file, a denied folder and open files.
struct DeniedPathsFixture {
    /// The denied file, relative to the root.
    static let deniedFile = "secrets/addresses.json"

    /// The open file next to the denied file: its name starts with the name
    /// of the denied file.
    static let neighborFile = "secrets/addresses.json.bak"

    /// The folder that holds the denied file. The folder itself is open.
    static let secretsFolder = "secrets"

    /// The denied folder, relative to the root.
    static let deniedFolder = "vault"

    /// A file in the denied folder.
    static let fileInDeniedFolder = "vault/key.txt"

    /// A folder in the denied folder.
    static let folderInDeniedFolder = "vault/inner"

    /// An open file at the root.
    static let openFile = "notes.txt"

    /// The word each file holds, so each one matches a grep for it.
    static let needle = "needle"

    /// The text of each file.
    static let text = needle + "\n"

    /// The reason that a search gives for a denied path it skipped.
    static let deniedReason = "denied"

    /// The canonical session folder.
    let root: URL

    /// The denied paths of the host: the denied file and the denied folder,
    /// as absolute URLs.
    let deniedPaths: FilesDeniedPaths

    /// Writes the files of the fixture into a folder.
    ///
    /// - Parameter root: The canonical session folder.
    /// - Throws: An error when a file or a folder cannot be written.
    init(in root: URL) throws {
        self.root = root
        for path in [Self.deniedFile, Self.neighborFile, Self.fileInDeniedFolder, Self.openFile] {
            let url = root.appendingPathComponent(path, isDirectory: false)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(Self.text.utf8).write(to: url)
        }
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent(Self.folderInDeniedFolder, isDirectory: true),
            withIntermediateDirectories: true)
        deniedPaths = Self.deniedPaths(in: root)
    }

    /// The denied paths of the host in a folder: the denied file and the
    /// denied folder, as absolute URLs.
    ///
    /// - Parameter root: The folder that holds them.
    /// - Returns: The denied paths.
    static func deniedPaths(in root: URL) -> FilesDeniedPaths {
        FilesDeniedPaths([
            root.appendingPathComponent(deniedFile, isDirectory: false),
            root.appendingPathComponent(deniedFolder, isDirectory: true),
        ])
    }

    /// Writes the files of the fixture into a new temporary folder.
    ///
    /// - Parameter name: The name of the temporary folder.
    /// - Throws: An error when a file or a folder cannot be written.
    init(named name: String) throws {
        try self.init(in: TestSupport.canonicalDirectory(TestSupport.makeTemporaryDirectory(named: name)))
    }

    /// The session context over the fixture, with its denied paths.
    ///
    /// - Parameter allowSymlinks: Whether the path guard follows a symlink.
    /// - Returns: The context.
    func context(allowSymlinks: Bool) -> FileContext {
        FileContext(root: root, allowSymlinks: allowSymlinks, deniedPaths: deniedPaths)
    }

    /// The absolute path of a path of the fixture.
    ///
    /// - Parameter path: The path, relative to the root.
    /// - Returns: The absolute path.
    func absolutePath(_ path: String) -> String {
        root.appendingPathComponent(path).path
    }

    /// Makes a symbolic link in the root.
    ///
    /// - Parameters:
    ///   - name: The name of the link, relative to the root.
    ///   - target: The path that the link points at, relative to the root.
    /// - Throws: An error when the link cannot be made.
    func link(_ name: String, to target: String) throws {
        try Self.link(name, to: target, in: root)
    }

    /// Makes a symbolic link in a folder.
    ///
    /// - Parameters:
    ///   - name: The name of the link, relative to the folder.
    ///   - target: The path that the link points at, relative to the folder.
    ///   - root: The folder.
    /// - Throws: An error when the link cannot be made.
    static func link(_ name: String, to target: String, in root: URL) throws {
        try FileManager.default.createSymbolicLink(
            atPath: root.appendingPathComponent(name).path,
            withDestinationPath: root.appendingPathComponent(target).path)
    }

    /// Tells if a correction is the refusal of a denied path.
    ///
    /// - Parameter correction: The correction of a verb, or `nil`.
    /// - Returns: `true` when the correction says that the host denies the
    ///   path.
    static func isDenied(_ correction: String?) -> Bool {
        correction?.contains(PathGuard.deniedDescription) == true
    }
}
