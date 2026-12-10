// `FilesFolderWatch` — how the change feed of the `files` GraphQL endpoint
// watches the session folder: with the folder watcher of the host, or not.
//
// An app process uses ONE `FolderWatcher` (FolderWatch, "One watcher for each
// process"): each watcher has its own FSEvents stream, and the system can
// refuse a stream when a process has too many. Thus the package makes no
// watcher. The host gives its watcher, or it says in words that the session
// folder has no watch. The value has no default, so each host makes the
// decision.

import FolderWatch

/// How the files capability watches its session folder for the change feed
/// of the `files` GraphQL endpoint.
///
/// `FolderWatcher` is in the `FolderWatch` package. The host adds its product
/// `FolderWatch` to its target, and imports it.
///
/// ```swift
/// import FolderWatch
///
/// let folderWatcher = FolderWatcher()  // the one watcher of the app process
/// let builder = MultiTool.Builder(mode: .open)
///     .withFiles(root: workspaceURL, deniedPaths: .none, folderWatch: .watcher(folderWatcher))
/// ```
public enum FilesFolderWatch: Sendable {

    /// Watch the session folder with this folder watcher. Give the ONE
    /// `FolderWatcher` of the host process, the same watcher that the host
    /// gives to its other packages.
    case watcher(FolderWatcher)

    /// No watch of the disk. The change feed starts no FSEvents stream, and
    /// it gives only the changes that the verbs and the mutations of the
    /// session make.
    case none
}
