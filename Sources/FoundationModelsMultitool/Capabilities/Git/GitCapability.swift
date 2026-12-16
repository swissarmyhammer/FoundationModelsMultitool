// `GitCapability` — the `git` noun, and the `git` GraphQL group.
//
// git.md § "Proposed shape": a capability with `noun = "git"`, built the same
// way as `FilesCapability` beside it. The type holds no logic of its own. It
// names the noun one time, it makes the one `GitContext` of the session, and
// it gives the group of the `GitGraph` endpoint over that context.
//
// **Git is a GraphQL group only** (Extras `docs/SHARED-SURFACES.md`, "The
// unified namespace", part 3: "GraphQL only, no tool"). The capability gives
// no tool, so the registry renders no `tools.git.*` verb and no search entry.
// The model reads the repository through the tool `graphql`, in the group
// `git`. The engines of the group (`Commit`, `Log`, `Diff`, `Blame`,
// `Changes`, `Branches`) stay in this folder.
//
// **The capability is off by default**, and nothing here makes it otherwise.
// eventplan.md § "The capability contract": "The modules are opt-in ... They
// are off by default." A host that never calls
// `MultiTool.Builder.withGit(root:)` gives no `git` group.
//
// **The capability is read-only** (git.md § "Decisions", item 2). No field
// changes the repository. The model changes files with `tools.files.*` and
// runs other git commands with `tools.shell.*`, when the host mounts those
// capabilities.

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The git capability: one noun, and the `git` GraphQL group that reads the
/// repository that contains the root.
///
/// ```swift
/// let surface = try MultiTool.Builder(mode: .open)
///     .withGit(root: workspaceURL, folderWatch: .watcher(folderWatcher))  // the group `git`
///     .build()
/// ```
///
/// `MultiTool.Builder.withGit(root:folderWatch:)` is the short form of
/// `withCapability(GitCapability(root:folderWatch:))`. Register this type
/// directly where a host builds the capability one time and hands it on.
///
/// **The change feed needs the folder watcher of the host.** The `git` group
/// has the `cursor` query and the `gitChanged` subscription, and the source of
/// their changes is a watch of the work folder and the `.git` folder with the
/// ONE `FolderWatcher` of the host process (`FilesFolderWatch`, the value of the
/// files capability). The package makes no watcher. A host that gives none
/// (`.none`, the default) gets a group with no change feed: `cursor` and
/// `changes` refuse with `NO_CHANGE_FEED`.
public struct GitCapability: Capability {

    /// The noun of the capability.
    ///
    /// The capability OWNS this noun: `MultiTool.Builder.withCapability(_:)`
    /// claims the whole `tools.git` namespace, so a second registration
    /// under it fails loudly at `buildRegistry()` rather than quietly at
    /// dispatch. The claim holds with no verb.
    public let noun = "git"

    /// The tools of the capability: none. Git is a GraphQL group only.
    public let tools: [any Tool] = []

    /// The one context of the session: the root, the path guard, and the
    /// repository that contains the root. The endpoint
    /// of the group gets this context.
    let context: GitContext

    /// The `git` GraphQL endpoint over ``context``, with the change feed of
    /// the folder watcher that the host gave. The capability makes it one time,
    /// so the group and each caller share one feed.
    let graph: GitGraph

    /// The GraphQL catalog groups of the capability: the group `git` of the
    /// `git` endpoint over ``context`` (``GitGraph/catalogGroup``).
    public var graphQLGroups: [GraphQLCatalogGroup] {
        [graph.catalogGroup]
    }

    /// Makes the git capability over one session root.
    ///
    /// The initializer builds one `GitContext` for the endpoint of the group.
    /// It never throws: a root in no repository is not an error here, and
    /// each field answers it with an error of its own.
    ///
    /// - Parameters:
    ///   - root: The session working directory: the boundary every path is
    ///     confined to, and the base a relative path resolves against. The
    ///     root can be a subfolder of the repository.
    ///   - folderWatch: How the change feed of the `git` GraphQL endpoint
    ///     watches the repository. Give `.watcher(_:)` with the ONE
    ///     `FolderWatcher` of the host process. The default is `.none`: the
    ///     package makes no watcher, and the group has no change feed
    ///     (`NO_CHANGE_FEED`).
    public init(root: URL, folderWatch: FilesFolderWatch = .none) {
        context = GitContext(root: root)
        graph = GitGraph(context: context, folderWatch: folderWatch)
    }

    /// Ends the watch of the repository that a `cursor` or a `gitChanged`
    /// call of the group started (``GitGraph/close()``).
    /// `MultiTool.Registry.close()` calls it at the end of the session.
    public func close() async {
        await graph.close()
    }
}
