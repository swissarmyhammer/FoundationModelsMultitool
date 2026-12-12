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
// `MultiTool.Builder.withGit(root:deniedPaths:)` gives no `git` group.
//
// **The capability is read-only** (git.md § "Decisions", item 2). No field
// changes the repository. The model changes files with `tools.files.*` and
// runs other git commands with `tools.shell.*`, when the host mounts those
// capabilities.
//
// **The capability takes the denied paths of the host** (card `^n6fen6w`),
// the same `FilesDeniedPaths` as the files capability. A repository at the
// home of the agent holds the record of its secrets, and no field gives the
// content of a denied path.

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The git capability: one noun, and the `git` GraphQL group that reads the
/// repository that contains the root.
///
/// ```swift
/// let surface = try MultiTool.Builder(mode: .open)
///     .withGit(root: workspaceURL, deniedPaths: .none)        // the group `git`
///     .build()
/// ```
///
/// `MultiTool.Builder.withGit(root:deniedPaths:)` is the short form of
/// `withCapability(GitCapability(root:deniedPaths:))`. Register this type
/// directly where a host builds the capability one time and hands it on.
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

    /// The one context of the session: the root, the path guard with the
    /// denied paths, and the repository that contains the root. The endpoint
    /// of the group gets this context.
    let context: GitContext

    /// The GraphQL catalog groups of the capability: the group `git` of the
    /// `git` endpoint over ``context`` (``GitGraph/catalogGroup``).
    public var graphQLGroups: [GraphQLCatalogGroup] {
        [GitGraph(context: context).catalogGroup]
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
    ///   - deniedPaths: The paths whose content no field gives, with each
    ///     path below a denied folder (``FilesDeniedPaths``). No default: a
    ///     host that denies nothing gives `.none`.
    public init(root: URL, deniedPaths: FilesDeniedPaths) {
        context = GitContext(root: root, deniedPaths: deniedPaths)
    }
}
