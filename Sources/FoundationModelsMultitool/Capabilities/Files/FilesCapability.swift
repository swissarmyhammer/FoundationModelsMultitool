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
// are off by default." A host that never calls `MultiTool.Builder.withFiles(root:folderWatch:)`
// renders no `tools.files` namespace at all.
//
// **The initializer's arguments are the whole configuration.**
// The `root` and the `additionalRoots` are the places `PathGuard` looks a
// path up in, `recordsChanges` turns the change journal on, `excludePatterns`
// names the files that each search walk skips — see `FileContext`, which
// owns each of those decisions. Multitool
// gives no default exclude pattern: the host knows which folders are its own
// (the ACP agent gives `.acp-agent/`).

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The files capability: one noun, the `files` noun tool, and the `files`
/// GraphQL group.
///
/// ```swift
/// let surface = try MultiTool.Builder(mode: .open)
///     .withFiles(root: workspaceURL, folderWatch: .watcher(folderWatcher))
///     .build()  // tools.files.search, .read, .write, .edit, .list, .trash
/// ```
///
/// `MultiTool.Builder.withFiles(root:additionalRoots:recordsChanges:excludePatterns:folderWatch:)`
/// is the short form of `withCapability(try FilesCapability(...))`, and it
/// takes the same five arguments. `folderWatch` has no default: the host gives its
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
    /// The initializer builds one `FileContext` from its arguments and
    /// gives that context to the `files` tool and to the `files` GraphQL
    /// endpoint (``FilesGraph``). The context examines nothing at
    /// construction, and each path question gets its answer at each call, as
    /// a correction in the result of the operation.
    ///
    /// - Parameters:
    ///   - root: The session working directory: the base a relative path
    ///     resolves against, and a place a path can be in.
    ///   - additionalRoots: Extra places a path can be in, alongside `root`.
    ///     The default, empty, keeps the session in `root` alone.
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
        recordsChanges: Bool = false,
        excludePatterns: [String] = [],
        folderWatch: FilesFolderWatch
    ) throws {
        // The one context of the session. The tool and the endpoint hold it,
        // which is why a read sees a write and the journal is one journal.
        let context = FileContext(
            root: root,
            additionalRoots: additionalRoots,
            recordsChanges: recordsChanges,
            excludePatterns: excludePatterns)

        self.context = context
        self.tools = [try FilesTool(context: context)]
        self.graph = FilesGraph(context: context, folderWatch: folderWatch)
    }

    /// Ends the watch of the session folder that a `cursor` or a `changes`
    /// call of the `files` endpoint started, and ends each running `changes`
    /// subscription. When the call returns, the folder watcher of the host
    /// does not watch the session folder for this capability, and no later
    /// call starts the watch again. A second call does nothing.
    ///
    /// `MultiTool.Registry.close()` calls it at the end of the session. The
    /// tool and the endpoint still read and write the files after it, with no
    /// watch of the disk; a `changes` subscription ends at once with
    /// `ENDPOINT_CLOSED`.
    public func close() async {
        await graph.close()
    }
}
