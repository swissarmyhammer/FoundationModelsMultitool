// `resolvedPath(_:)` — the one `realpath(3)` resolver of this package.
//
// The git capability compares the work folder of a repository with its root,
// and libgit2 gives real paths (`/private/var/...` on macOS). The resolver of
// Foundation runs the other way: `URL(fileURLWithPath: "/private/tmp")
// .resolvingSymlinksInPath().path` gives back `/tmp`. Thus each side of such a
// comparison goes through `realpath(3)`, and through this one copy of that
// step, so that two copies cannot give two different paths.

import Foundation

/// The `realpath(3)` of `path`, or `path` as it is when it cannot resolve —
/// most often because it does not exist yet.
///
/// **The one resolver of this module, and the one each caller must use.** The
/// path it gives is the physical path, with each symbolic link followed: the
/// path that the kernel resolved, and the path `/bin/pwd` prints. A test that
/// compares a printed directory with an expected one resolves the expected
/// one here.
///
/// - Parameter path: The path to resolve.
/// - Returns: The resolved path, or `path` unchanged.
func resolvedPath(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
}

/// The path that a call at `path` reaches, also when nothing is there.
///
/// ``resolvedPath(_:)`` gives a path with nothing at its end as it is, so a
/// link in a folder of it stays in the text. This function resolves the
/// deepest folder that is there, follows a link that goes to nothing, and puts
/// the absent names after the result. A question to the host about a file uses
/// it: a rule about a folder must select a file that is not there as it
/// selects one that is.
///
/// - Parameter path: The absolute path.
/// - Returns: The path that is reached.
func reachedPath(_ path: String) -> String {
    reachedPath(path, linksLeft: Int(MAXSYMLINKS))
}

/// Does the work of ``reachedPath(_:)``.
///
/// - Parameters:
///   - path: The absolute path.
///   - linksLeft: The number of links to nothing that can still be followed,
///     which ends a loop of links.
/// - Returns: The path that is reached.
private func reachedPath(_ path: String, linksLeft: Int) -> String {
    guard !FileManager.default.fileExists(atPath: path) else { return resolvedPath(path) }
    let text = path as NSString
    let parent = text.deletingLastPathComponent
    guard !parent.isEmpty, parent != path else { return path }
    let folder = reachedPath(parent, linksLeft: linksLeft) as NSString
    let location = folder.appendingPathComponent(text.lastPathComponent)
    guard linksLeft > 0,
        let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: location)
    else {
        return location
    }
    let target = destination.hasPrefix("/") ? destination : folder.appendingPathComponent(destination)
    return reachedPath(target, linksLeft: linksLeft - 1)
}
