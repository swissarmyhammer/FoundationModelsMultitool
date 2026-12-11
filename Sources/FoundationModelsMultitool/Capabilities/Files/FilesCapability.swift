// `FilesCapability` — the `files` noun, with the `files` noun tool and the
// `files` GraphQL group.
//
// eventplan.md § "Registration of capabilities: noun/verb": "Built-in
// capabilities and user capabilities are the same thing." Thus this type,
// like `ShellCapability` beside it, holds no logic of its own. It names the
// noun one time, it gives the one `FilesTool`, and it gives the group of the
// `FilesGraph` endpoint.
//
// **The capability is what makes the tool and the group one session.** One
// `FileContext` reaches the tool and the endpoint, thus `tools.files.read`
// reads what `tools.files.write` just wrote, and the writes of the tool and
// of the endpoint record into one change journal.
//
// **The capability is off by default**, and nothing here makes it otherwise.
// eventplan.md § "The capability contract": "The modules are opt-in ... They
// are off by default. This keeps the permission posture at the registry
// boundary." A host that never calls `MultiTool.Builder.withFiles(root:deniedPaths:folderWatch:)`
// renders no `tools.files` namespace at all.
//
// **The boundary of the session is the initializer's whole configuration.**
// The `root` and the `additionalRoots` become the `PathGuard` workspace
// boundaries, `readOnly` stops the writes, `allowSymlinks` selects whether
// the guard resolves a symlink or rejects it, `recordsChanges` turns the
// change journal on, `excludePatterns` names the files that each search walk
// skips, and `deniedPaths` names the paths that the guard refuses — see
// `FileContext`, which owns each of those decisions. Multitool gives no
// default exclude pattern and no default denied path: the host knows which
// folders are its own (the ACP agent gives `.acp-agent/`).

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The files capability: one noun, the `files` noun tool, and the `files`
/// GraphQL group.
///
/// ```swift
/// let surface = try MultiTool.Builder(mode: .open)
///     .withFiles(root: workspaceURL, deniedPaths: .none, folderWatch: .watcher(folderWatcher))
///     .build()  // tools.files.search, .read, .write, .edit, .list, .trash
/// ```
///
/// `MultiTool.Builder.withFiles(root:additionalRoots:readOnly:allowSymlinks:recordsChanges:excludePatterns:deniedPaths:folderWatch:)`
/// is the short form of `withCapability(try FilesCapability(...))`, and it
/// takes the same eight arguments. `deniedPaths` has no default: the host
/// names the paths that the capability refuses, or gives `.none`
/// (``FilesDeniedPaths``). `folderWatch` has no default: the host gives its
/// one `FolderWatcher`, or `.none` for no watch of the disk
/// (``FilesFolderWatch``). Register this type directly where a host builds
/// the capability once and hands it on.
///
/// The one tool of the capability is ``FilesTool``. Its model view (each
/// operation with tool exposure) renders as the verbs `tools.files.search`,
/// `.read`, `.write`, `.edit`, `.list` and `.trash`. Each other operation on
/// the files (patch the files, make a folder, remove a folder) is a field of
/// the `files` GraphQL group only, which the model reaches through the tool
/// `graphql`.
public struct FilesCapability: Capability {

    /// The one namespace each verb of this capability renders under — the
    /// first segment of `tools.files.<verb>`.
    ///
    /// The capability OWNS this noun: `MultiTool.Builder.withCapability(_:)`
    /// claims the whole `tools.files` namespace, so a second registration
    /// under it fails loudly at `buildRegistry()` rather than quietly at
    /// dispatch.
    public let noun = "files"

    /// The one tool of the capability: the `files` noun tool
    /// (``FilesTool``). The registry renders one verb for each operation of
    /// its model view.
    public let tools: [any Tool]

    /// The one context of the session: the context of the tool and of the
    /// endpoint.
    let context: FileContext

    /// The `files` GraphQL endpoint of the session (MT-11), over the same
    /// file context as the tool.
    let graph: FilesGraph

    /// The GraphQL catalog groups of the capability: the one group `files` of
    /// its endpoint (``FilesGraph/catalogGroup``).
    public var graphQLGroups: [GraphQLCatalogGroup] {
        [graph.catalogGroup]
    }

    /// Makes the files capability over one session context.
    ///
    /// The initializer builds one `FileContext` from its seven arguments and
    /// gives that context to the `files` tool and to the `files` GraphQL
    /// endpoint (``FilesGraph``). The context examines nothing at
    /// construction, and each path question gets its answer at each call, as
    /// a correction in the result of the operation.
    ///
    /// - Parameters:
    ///   - root: The session working directory: the boundary every path is
    ///     confined to, and the base a relative path resolves against.
    ///   - additionalRoots: Extra workspace boundaries paths may also resolve
    ///     within, alongside `root`. The default, empty, confines the session
    ///     to `root` alone.
    ///   - readOnly: Whether the session forbids the writes. The default,
    ///     `false`, lets them run.
    ///   - allowSymlinks: Whether the path guard resolves symlinks rather
    ///     than rejecting them. The default, `false`, is the secure default.
    ///   - recordsChanges: Whether the writes record what they changed. When
    ///     `true`, each `write file`, `edit file` and `trash file` call that
    ///     lands delivers its changes to the session as one `.progress`
    ///     `OperationEvent` whose `detail` is the `fileChanges` envelope; a
    ///     host reads it with `FileChangeSet.init(operationEventDetail:)`.
    ///     A call with no session keeps them in the change journal for a
    ///     drain. The default, `false`, records nothing.
    ///   - excludePatterns: The host exclude patterns, in gitignore syntax
    ///     (for example `.acp-agent/`, `*.log`, `!keep.log`), relative to
    ///     `root`. `tools.files.search` skips each file that the patterns
    ///     exclude when it walks a folder tree, the same way it skips a file
    ///     that `.gitignore` ignores. A read, a write, an edit, or a search
    ///     of one explicit file does not change. The patterns stay on when a
    ///     call sets `respectGitIgnore` to `false`: the model sets that
    ///     argument, but the patterns are the rule of the host, and the model
    ///     must not turn them off. Otherwise one search with
    ///     `respectGitIgnore: false` finds the hidden files again. The
    ///     default, empty, excludes nothing.
    ///   - deniedPaths: The paths that the capability refuses, with each path
    ///     below a denied folder (``FilesDeniedPaths``). Each operation
    ///     refuses such a path, the `files` GraphQL endpoint refuses it with
    ///     the code `PATH_DENIED`, and its change feed gives no change of it.
    ///     `tools.files.search` skips the files in it, and names each denied
    ///     path in its `skipped` list with the reason `denied`. The value has
    ///     no default: a host that denies nothing gives
    ///     ``FilesDeniedPaths/none``.
    ///   - folderWatch: How the change feed of the `files` GraphQL endpoint
    ///     watches the session folder. Give `.watcher(_:)` with the ONE
    ///     `FolderWatcher` of the host process: each watcher has its own
    ///     FSEvents stream, and the system can refuse a stream when there are
    ///     too many. Give `.none` for no watch of the disk: the feed then
    ///     starts no FSEvents stream, and it gives only the changes that the
    ///     tool and the mutations of the session make. The value has no
    ///     default: the package makes no watcher.
    /// - Throws: The error of `OperationTool.init` when the schema of the
    ///   operations of ``FilesTool`` cannot be fused.
    public init(
        root: URL,
        additionalRoots: Set<URL> = [],
        readOnly: Bool = false,
        allowSymlinks: Bool = false,
        recordsChanges: Bool = false,
        excludePatterns: [String] = [],
        deniedPaths: FilesDeniedPaths,
        folderWatch: FilesFolderWatch
    ) throws {
        // The one context of the session. The tool and the endpoint hold it,
        // which is why a read sees a write and the journal is one journal.
        let context = FileContext(
            root: root,
            additionalRoots: additionalRoots,
            readOnly: readOnly,
            allowSymlinks: allowSymlinks,
            recordsChanges: recordsChanges,
            excludePatterns: excludePatterns,
            deniedPaths: deniedPaths)

        self.context = context
        self.tools = [try FilesTool(context: context)]
        self.graph = FilesGraph(context: context, folderWatch: folderWatch)
    }
}
