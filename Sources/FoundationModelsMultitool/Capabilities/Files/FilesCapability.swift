// `FilesCapability` — the `files` noun, and the ten verbs that render under
// it.
//
// eventplan.md § "Registration of capabilities: noun/verb": "Built-in
// capabilities and user capabilities are the same thing." Thus this type,
// like `ShellCapability` beside it, holds no logic of its own. It names the
// noun one time, and it composes the ten verbs that were already written as
// plain `FoundationModels.Tool` conformers.
//
// **The capability is what makes the ten verbs one session.** Each verb's own
// doc comment promises that "the context it reads against is the context the
// files capability owns", and this type is where that promise is kept: one
// `FileContext` reaches every verb, thus `tools.files.read` reads what
// `tools.files.write` just wrote, and the mutating verbs record into one
// change journal.
//
// **The capability is off by default**, and nothing here makes it otherwise.
// eventplan.md § "The capability contract": "The modules are opt-in ... They
// are off by default. This keeps the permission posture at the registry
// boundary." A host that never calls `MultiTool.Builder.withFiles(root:deniedPaths:folderWatch:)`
// renders no `tools.files` namespace at all.
//
// **The boundary of the session is the initializer's whole configuration.**
// The `root` and the `additionalRoots` become the `PathGuard` workspace
// boundaries, `readOnly` gates the mutating verbs, `allowSymlinks` selects
// whether the guard resolves a symlink or rejects it, `recordsChanges`
// turns the change journal on, `excludePatterns` names the files that
// each search walk skips, and `deniedPaths` names the paths that the guard
// refuses — see `FileContext`, which owns each of those decisions.
// Multitool gives no default exclude pattern and no default denied path:
// the host knows which folders are its own (the ACP agent gives
// `.acp-agent/`).

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The files capability: one noun, and the ten verbs of the file session.
///
/// ```swift
/// let surface = try MultiTool.Builder(mode: .open)
///     .withFiles(root: workspaceURL, deniedPaths: .none, folderWatch: .watcher(folderWatcher))
///     .build()  // tools.files.read, .write, .makeDirectory, .removeDirectory,
///               //   .delete, .edit, .patch, .list, .glob, .grep
/// ```
///
/// `MultiTool.Builder.withFiles(root:additionalRoots:readOnly:allowSymlinks:recordsChanges:excludePatterns:deniedPaths:folderWatch:)`
/// is the short form of `withCapability(FilesCapability(...))`, and it takes
/// the same eight arguments. `deniedPaths` has no default: the host names the
/// paths that the capability refuses, or gives `.none`
/// (``FilesDeniedPaths``). `folderWatch` has no default: the host gives its
/// one `FolderWatcher`, or `.none` for no watch of the disk
/// (``FilesFolderWatch``). Register this type directly where a host builds
/// the capability once and hands it on.
///
/// The ten verbs render in the order they are listed:
///
/// | Path | What it does |
/// |---|---|
/// | `tools.files.read` | Reads a file's lines, whole or by window. |
/// | `tools.files.write` | Writes one file's whole content atomically. |
/// | `tools.files.makeDirectory` | Makes a directory, with its absent parent folders by default. |
/// | `tools.files.removeDirectory` | Removes a directory: an empty one by default, or a whole tree with `recursive: true`. |
/// | `tools.files.delete` | Deletes one file. A directory is `removeDirectory`. |
/// | `tools.files.edit` | Replaces anchored spans of one file, or its whole content. |
/// | `tools.files.patch` | Applies a multi-file patch envelope. |
/// | `tools.files.list` | Lists the entries of one directory. |
/// | `tools.files.glob` | Finds files by name pattern. |
/// | `tools.files.grep` | Searches file content by regular expression. |
public struct FilesCapability: Capability {

    /// The one namespace each verb of this capability renders under — the
    /// first segment of `tools.files.<verb>`.
    ///
    /// The capability OWNS this noun: `MultiTool.Builder.withCapability(_:)`
    /// claims the whole `tools.files` namespace, so a second registration
    /// under it fails loudly at `buildRegistry()` rather than quietly at
    /// dispatch.
    public let noun = "files"

    /// The ten verbs of the file session, in the order they render.
    ///
    /// Each one supplies its own second segment through `Tool.name`, so this
    /// array and the noun above are the whole of what the surface needs.
    public let tools: [any Tool]

    /// The `files` GraphQL endpoint of the session (MT-11), over the same
    /// file context as the verbs.
    let graph: FilesGraph

    /// The GraphQL endpoint of the capability: ``graph``. The top-level
    /// `runCode` tool gives it in its own `graphQLEndpoints` (D82).
    public var graphQLEndpoints: [any GraphQLEndpoint] {
        [graph]
    }

    /// The GraphQL catalog groups of the capability: the one group `files` of
    /// its endpoint (``FilesGraph/catalogGroup``).
    public var graphQLGroups: [GraphQLCatalogGroup] {
        [graph.catalogGroup]
    }

    /// Makes the files capability over one session context.
    ///
    /// The initializer builds one `FileContext` from its seven arguments and
    /// hands that context to each verb, which is what makes the ten verbs one
    /// session, and to the `files` GraphQL endpoint (``FilesGraph``). It never throws: the context validates nothing at
    /// construction, and every path question is answered per call, as a
    /// correction in the verb's own result.
    ///
    /// - Parameters:
    ///   - root: The session working directory: the boundary every path is
    ///     confined to, and the base a relative path resolves against.
    ///   - additionalRoots: Extra workspace boundaries paths may also resolve
    ///     within, alongside `root`. The default, empty, confines the session
    ///     to `root` alone.
    ///   - readOnly: Whether the session forbids the mutating verbs. The
    ///     default, `false`, lets them run.
    ///   - allowSymlinks: Whether the path guard resolves symlinks rather
    ///     than rejecting them. The default, `false`, is the secure default.
    ///   - recordsChanges: Whether the mutating verbs record what they
    ///     changed. When `true`, each `write`, `removeDirectory`, `edit` and
    ///     `patch` call that lands delivers its changes to the session as one `.progress`
    ///     `OperationEvent` whose `detail` is the `fileChanges` envelope; a
    ///     host reads it with `FileChangeSet.init(operationEventDetail:)`.
    ///     A verb called with no session keeps them in the change journal
    ///     for a drain. The default, `false`, records nothing.
    ///   - excludePatterns: The host exclude patterns, in gitignore syntax
    ///     (for example `.acp-agent/`, `*.log`, `!keep.log`), relative to
    ///     `root`. `tools.files.glob` and `tools.files.grep` skip each file
    ///     that the patterns exclude when they walk a folder tree, the same
    ///     way they skip a file that `.gitignore` ignores. A read, a write,
    ///     an edit, a patch, or a grep of one explicit file does not change.
    ///     The patterns stay on when a call sets `respectGitIgnore` to
    ///     `false`: the model sets that argument, but the patterns are the
    ///     rule of the host, and the model must not turn them off. Otherwise
    ///     one search with `respectGitIgnore: false` finds the hidden files
    ///     again. The default, empty, excludes nothing.
    ///   - deniedPaths: The paths that the capability refuses, with each path
    ///     below a denied folder (``FilesDeniedPaths``). Each verb refuses
    ///     such a path, the `files` GraphQL endpoint refuses it with the code
    ///     `PATH_DENIED`, and its change feed gives no change of it.
    ///     `tools.files.glob` and `tools.files.grep` skip the files in it, and
    ///     name each denied path in their `skipped` list with the reason
    ///     `denied`. The value has no default: a host that denies nothing
    ///     gives ``FilesDeniedPaths/none``.
    ///   - folderWatch: How the change feed of the `files` GraphQL endpoint
    ///     watches the session folder. Give `.watcher(_:)` with the ONE
    ///     `FolderWatcher` of the host process: each watcher has its own
    ///     FSEvents stream, and the system can refuse a stream when there are
    ///     too many. Give `.none` for no watch of the disk: the feed then
    ///     starts no FSEvents stream, and it gives only the changes that the
    ///     verbs and the mutations of the session make. The value has no
    ///     default: the package makes no watcher.
    public init(
        root: URL,
        additionalRoots: Set<URL> = [],
        readOnly: Bool = false,
        allowSymlinks: Bool = false,
        recordsChanges: Bool = false,
        excludePatterns: [String] = [],
        deniedPaths: FilesDeniedPaths,
        folderWatch: FilesFolderWatch
    ) {
        // The one context of the session. Every verb holds it, which is why
        // a read sees a write and the journal is one journal.
        let context = FileContext(
            root: root,
            additionalRoots: additionalRoots,
            readOnly: readOnly,
            allowSymlinks: allowSymlinks,
            recordsChanges: recordsChanges,
            excludePatterns: excludePatterns,
            deniedPaths: deniedPaths)

        self.tools = [
            Read(context: context),
            Write(context: context),
            MakeDirectory(context: context),
            RemoveDirectory(context: context),
            Delete(context: context),
            Edit(context: context),
            Patch(context: context),
            List(context: context),
            Glob(context: context),
            Grep(context: context),
        ]
        self.graph = FilesGraph(context: context, folderWatch: folderWatch)
    }
}
