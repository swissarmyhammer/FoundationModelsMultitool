// `FilesDeniedPaths` — the paths that the files capability and the git
// capability of a session must refuse, whatever path of a call leads to them.
//
// The source request: ACPAgent keeps the record of the addresses of its
// Keychain secrets in `secrets/addresses.json` in its local home. A secret
// resolves only at the address that a person set, so the model must not read
// or write that record. A root and the host exclude patterns cannot say this:
// the root holds the home, and an exclude pattern only hides a file from a
// search walk. Thus the host names the paths, and the path guard refuses each
// one, and each path below a denied folder, for each verb of the capability,
// for the `files` GraphQL endpoint, and for its change feed.
//
// The git capability takes the same value (card `^n6fen6w`): a repository at
// the home of the agent (a dotfiles repository) holds the same record. Its
// path guard refuses the same paths, and its lists and patches leave them
// out.
//
// The value has no default. A host that denies nothing writes `.none`, so
// each host makes the decision.

import Foundation

/// The paths that the files capability and the git capability of a session
/// refuse.
///
/// ```swift
/// let builder = MultiTool.Builder(mode: .open)
///     .withFiles(
///         root: workspaceURL,
///         deniedPaths: FilesDeniedPaths([homeURL.appendingPathComponent("secrets/addresses.json")]),
///         folderWatch: .watcher(folderWatcher))
/// ```
///
/// A denied path is a file or a folder. The guard refuses the path itself and
/// each path below it. It resolves symbolic links and `..` before the check,
/// and it compares by the rule of a volume with no letter case. Thus no
/// spelling of the path, no link to it and no link to a folder that holds it
/// gets to it. A path next to a denied path (for example
/// `secrets/addresses.json.bak` beside a denied `secrets/addresses.json`) is
/// not denied.
///
/// A denied path does not have to exist: the guard resolves the paths again
/// at each call, so a file that the host makes later is denied too.
public struct FilesDeniedPaths: Sendable, Equatable {

    /// No denied path: the capability can use each path in its roots.
    public static let none = FilesDeniedPaths([])

    /// The denied paths, as the host gave them.
    let urls: Set<URL>

    /// Makes the set of the denied paths.
    ///
    /// - Parameter urls: The file URLs of the denied files and folders. Give
    ///   absolute file URLs. A URL with an explicit base resolves against that
    ///   base. A relative path with no base (a relative `URL(string:)`), or
    ///   with the folder of the process as its base (a `URL(fileURLWithPath:)`
    ///   of a relative path), names a path relative to the session root, the
    ///   same as a relative path of a call.
    public init(_ urls: Set<URL>) {
        self.urls = urls
    }
}

extension FilesDeniedPaths {
    /// The denied paths of one call, resolved on the disk as it is at that
    /// call (``PathGuard/resolvedDeniedPaths()``).
    ///
    /// Each denied path has its physical path (each symbolic link followed,
    /// and a part that does not exist put after its deepest folder that
    /// exists) and its location (the physical path of its folder, then its
    /// own name). The two differ only for a denied path that is itself a
    /// symbolic link. A path is denied when one of those forms holds it, by
    /// the comparison of ``PathContainment/path(_:isCaselesslyContainedBy:)``.
    struct Resolved: Sendable {
        /// One denied path.
        struct Entry: Sendable {
            /// The physical path of the denied path: the path that a search
            /// names when it skips a file in it.
            let path: String

            /// Each form of the denied path that a checked path must not be
            /// in: the physical path and the location.
            let forms: [String]
        }

        /// No denied path.
        static let none = Resolved(entries: [])

        /// Each denied path.
        let entries: [Entry]

        /// Whether no path is denied, so a check has no work to do.
        var isEmpty: Bool {
            entries.isEmpty
        }

        /// The denied path that holds a path, or `nil` when the path is open.
        ///
        /// - Parameter path: an absolute path, resolved the way the denied
        ///   paths are resolved.
        /// - Returns: the physical path of the denied path that is the path or
        ///   one of its folders.
        func denial(of path: String) -> String? {
            entries.first { entry in
                entry.forms.contains { form in PathContainment.path(path, isCaselesslyContainedBy: form) }
            }?.path
        }

        /// The first denied path inside a folder, or `nil` when the folder
        /// holds none. A removal of such a folder would remove the denied
        /// path too.
        ///
        /// - Parameter folder: the absolute physical path of the folder.
        /// - Returns: the physical path of a denied path in the folder.
        func deniedPath(inside folder: String) -> String? {
            entries.first { entry in
                entry.forms.contains { form in PathContainment.path(form, isCaselesslyContainedBy: folder) }
            }?.path
        }
    }
}
