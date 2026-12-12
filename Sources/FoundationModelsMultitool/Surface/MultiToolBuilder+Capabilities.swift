import Foundation
import FoundationModelsExtras

/// The short forms of `MultiTool.Builder` for the built-in capabilities.
///
/// Each method here makes one capability and records it through
/// `withCapability(_:)` or `withCapability(_:replacing:)`. No method here
/// writes the recorded registrations directly, so the storage of the builder
/// stays `private` in `MultiToolBuilder.swift`.
extension MultiTool.Builder {
    /// Queues the shell capability under the noun `shell`: its one tool,
    /// the `shell` noun tool, renders as `tools.shell.run`,
    /// `tools.shell.read` and `tools.shell.search`. It is a short form of
    /// `withCapability(try ShellCapability(...))`, so the verbs render and
    /// the noun is owned as any other capability's are.
    ///
    /// **The shell is OFF by default.** A builder that never calls this
    /// renders no `tools.shell` namespace at all.
    ///
    /// - Parameters:
    ///   - storeDirectory: the directory the captured output of each run is
    ///     written into. Defaults to `.shell` in the temporary folder of the
    ///     user.
    ///     No code removes the output, in each directory: the user removes it by hand. See
    ///     `ShellStore.init(storeDirectory:)`.
    ///   - outputChunkStream: the live view of the output a subscribed host
    ///     reads. Defaults to teeing nothing.
    ///   - defaultWorkingDirectory: the directory a `tools.shell.run` call
    ///     runs in when it omits `workingDirectory`. Defaults to the
    ///     current directory of this process. A host with a session root
    ///     passes that root.
    /// - Throws: what `ShellStore.init(storeDirectory:)` throws when the
    ///   store cannot prepare, and the error of `OperationTool.init` when the
    ///   schema of the operations of `ShellTool` cannot be fused.
    @discardableResult
    public func withShell(
        storeDirectory: URL? = nil,
        outputChunkStream: ShellOutputChunkStream? = nil,
        defaultWorkingDirectory: URL? = nil
    ) throws -> Self {
        try withShell(
            store: try ShellStore(storeDirectory: storeDirectory),
            outputChunkStream: outputChunkStream,
            defaultWorkingDirectory: defaultWorkingDirectory)
    }

    /// Queues the shell capability over a store that other capabilities may
    /// share — the short form of
    /// `withCapability(try ShellCapability(store:...))`.
    ///
    /// A host that runs several sessions in one working directory hands each
    /// session's builder the one `ShellStore` of that directory, thus each
    /// session reads the history of every other.
    ///
    /// - Parameters:
    ///   - store: the history and output store the operations record into.
    ///   - sessionID: the session the operations run commands for, read each
    ///     time a command runs, which each result names as its `sessionID`.
    ///     Defaults to none.
    ///   - outputChunkStream: the live view of the output a subscribed host
    ///     reads. Defaults to teeing nothing.
    ///   - defaultWorkingDirectory: the directory a `tools.shell.run` call
    ///     runs in when it omits `workingDirectory`. Defaults to the
    ///     current directory of this process.
    /// - Throws: the error of `OperationTool.init` when the schema of the
    ///   operations of `ShellTool` cannot be fused.
    @discardableResult
    public func withShell(
        store: ShellStore,
        sessionID: @escaping @Sendable () -> String? = { nil },
        outputChunkStream: ShellOutputChunkStream? = nil,
        defaultWorkingDirectory: URL? = nil
    ) throws -> Self {
        // The spawn observer of this builder, when a test gave one, sees
        // each spawn of the shell.
        let observer = spawnObserver
        return withCapability(
            try ShellCapability(
                store: store,
                sessionID: sessionID,
                outputChunkStream: outputChunkStream,
                defaultWorkingDirectory: defaultWorkingDirectory,
                runWillSpawn: { _ in observer?() }))
    }

    /// Queues the files capability under the noun `files`, through
    /// `withCapability(_:)`: its one tool, the `files` noun tool, renders as
    /// `tools.files.search`, `tools.files.read`, `tools.files.write`,
    /// `tools.files.edit`, `tools.files.list` and `tools.files.trash`, and
    /// its `files` GraphQL group has the other operations on the files.
    ///
    /// **Files is OFF by default.** A builder that never calls this
    /// renders no `tools.files` namespace at all.
    ///
    /// The files capability acquires no resource at construction: the
    /// session context examines nothing at the start, and each path question
    /// gets its answer at each call, as a correction in the result of the
    /// operation. The method throws only when the schema of the operations
    /// of `FilesTool` cannot be fused.
    ///
    /// - Parameters:
    ///   - root: the session working directory: the boundary every path
    ///     is confined to, and the base a relative path resolves against.
    ///   - additionalRoots: extra workspace boundaries paths may also
    ///     resolve within, alongside `root`. Defaults to none.
    ///   - readOnly: whether the session forbids the writes. Defaults to
    ///     letting them run.
    ///   - allowSymlinks: whether the path guard resolves symlinks rather
    ///     than rejecting them. Defaults to rejecting them.
    ///   - recordsChanges: whether the writes record what they changed. When
    ///     `true`, each `write`, `edit` and `trash` call that lands delivers
    ///     its changes to the session as one `.progress` `OperationEvent`
    ///     whose `detail` is the `fileChanges` envelope; a host reads it with
    ///     `FileChangeSet.init(operationEventDetail:)`. A call with no
    ///     session keeps them in the change journal for a drain. Defaults to
    ///     recording nothing.
    ///   - excludePatterns: the host exclude patterns, in gitignore syntax
    ///     (for example `.acp-agent/`, `*.log`, `!keep.log`), relative to
    ///     `root`. `tools.files.search` skips each file that the patterns
    ///     exclude when it walks a folder tree. A call with an explicit path
    ///     does not change. The patterns stay on when
    ///     a call sets `respectGitIgnore` to `false`: the model sets that
    ///     argument, but the patterns are the rule of the host, and the
    ///     model must not turn them off. Defaults to none.
    ///   - deniedPaths: the paths that the capability refuses, with each
    ///     path below a denied folder, whatever path of a call leads to them
    ///     (``FilesDeniedPaths``). The operations, the `files` GraphQL
    ///     endpoint (code `PATH_DENIED`) and its change feed refuse them, and
    ///     `tools.files.search` skips them and says so. No default: a host
    ///     that denies nothing gives `.none`.
    ///   - folderWatch: how the change feed of the `files` GraphQL endpoint
    ///     watches `root`. Give `.watcher(_:)` with the ONE `FolderWatcher`
    ///     of the host process: each watcher has its own FSEvents stream, and
    ///     the system can refuse a stream when there are too many. Give
    ///     `.none` for no watch of the disk: the feed then starts no FSEvents
    ///     stream, and it gives only the changes that the operations and the
    ///     mutations of the session make. No default: the package makes no
    ///     watcher.
    /// - Throws: the error of `OperationTool.init` when the schema of the
    ///   operations of `FilesTool` cannot be fused.
    @discardableResult
    public func withFiles(
        root: URL,
        additionalRoots: Set<URL> = [],
        readOnly: Bool = false,
        allowSymlinks: Bool = false,
        recordsChanges: Bool = false,
        excludePatterns: [String] = [],
        deniedPaths: FilesDeniedPaths,
        folderWatch: FilesFolderWatch
    ) throws -> Self {
        withCapability(
            try FilesCapability(
                root: root,
                additionalRoots: additionalRoots,
                readOnly: readOnly,
                allowSymlinks: allowSymlinks,
                recordsChanges: recordsChanges,
                excludePatterns: excludePatterns,
                deniedPaths: deniedPaths,
                folderWatch: folderWatch
            )
        )
    }

    /// Queues the git capability under the noun `git`, through
    /// `withCapability(_:)`. Git is a GraphQL group only: the capability
    /// gives the group `git` and no tool, so no `tools.git.*` verb renders.
    ///
    /// **Git is OFF by default.** A builder that never calls this gives no
    /// `git` group at all.
    ///
    /// This method does not throw. The git capability acquires no resource
    /// that can fail at construction: a root in no repository is not an
    /// error here, and each field of the group answers it with an error of
    /// its own.
    ///
    /// A second call is a second claim on the noun `git`, and
    /// `buildRegistry()` fails with `.duplicateNoun`.
    ///
    /// - Parameters:
    ///   - root: the session working directory: the boundary every path is
    ///     confined to, and the base a relative path resolves against. It can
    ///     be a subfolder of the repository.
    ///   - deniedPaths: the paths whose content no field gives, with each
    ///     path below a denied folder, whatever path of a call leads to them
    ///     (``FilesDeniedPaths``). A path argument in one gets the code
    ///     `PATH_DENIED`, each list leaves it out, and each patch leaves out
    ///     its section. The group has no field that writes. No default: a
    ///     host that denies nothing gives `.none`.
    @discardableResult
    public func withGit(root: URL, deniedPaths: FilesDeniedPaths) -> Self {
        withCapability(GitCapability(root: root, deniedPaths: deniedPaths))
    }

    /// Queues the environment capability under the noun `environment`,
    /// through `withCapability(_:)`. The environment is a GraphQL group
    /// only: the capability gives the group `environment` and no tool, so no
    /// `tools.environment.*` verb renders.
    ///
    /// **Environment is OFF by default.** A builder that never calls this
    /// gives no `environment` group at all.
    ///
    /// Like `withGit(root:deniedPaths:)`, this method does not throw. The
    /// capability gets no resource at construction: each field reads the
    /// process at the time of each call.
    ///
    /// A second call is a second claim on the noun `environment`, and
    /// `buildRegistry()` fails with `.duplicateNoun`, the same as for a
    /// second `withGit(root:deniedPaths:)`.
    @discardableResult
    public func withEnvironment() -> Self {
        withCapability(EnvironmentCapability())
    }

    /// Queues the environment capability over a context that the caller
    /// gives. The rules of `withEnvironment()` apply.
    ///
    /// - Parameter context: The inputs that each field reads. A test gives
    ///   its own inputs, thus no field reads the real process.
    @discardableResult
    func withEnvironment(context: EnvironmentContext) -> Self {
        withCapability(EnvironmentCapability(context: context))
    }

    /// Queues the web capability under the noun `web`, through
    /// `withCapability(_:)`: its one tool, the `web` noun tool, renders as
    /// `tools.web.search` and `tools.web.read`.
    ///
    /// **Web is OFF by default.** A builder that never calls this renders
    /// no `tools.web` namespace.
    ///
    /// The web capability gets no resource at construction: it sends no
    /// request, and each network question is answered per call, as a
    /// correction in the result of the operation. The method throws only
    /// when the schema of the operations of `WebTool` cannot be fused.
    ///
    /// **The last call wins.** The builder holds at most one web
    /// capability. A second call replaces the earlier web capability at
    /// its position, and gives no error. A different owner of the noun
    /// `web` — `register(noun:tool:)`, `addGroup(named:_:)`, or an MCP
    /// server named `web` — still makes `buildRegistry()` fail. When a verb
    /// of that owner has the name of a web verb, the two paths collide
    /// first, and the failure is `.duplicateName`. Otherwise the failure is
    /// `.duplicateNoun`.
    ///
    /// - Parameters:
    ///   - configuration: the search providers in the order to try, the
    ///     fetch policy, and the environment that the API keys come from.
    ///     Defaults to `.fromEnvironment()`: each keyed provider whose
    ///     variable is set, then the keyless providers. A host that wants
    ///     no environment read gives `.keyless` or its own list.
    ///   - sessionConfiguration: the configuration of the one
    ///     `URLSession` of the capability. Defaults to `.ephemeral`.
    /// - Throws: the error of `OperationTool.init` when the schema of the
    ///   operations of `WebTool` cannot be fused.
    @discardableResult
    public func withWeb(
        configuration: WebConfiguration = .fromEnvironment(),
        sessionConfiguration: URLSessionConfiguration = .ephemeral
    ) throws -> Self {
        try withWeb(
            configuration: configuration, sessionConfiguration: sessionConfiguration,
            resolver: SystemHostResolver())
    }

    /// Queues the web capability, with the resolver of its address guard.
    /// The rules of `withWeb(configuration:sessionConfiguration:)` apply.
    ///
    /// - Parameters:
    ///   - configuration: the search providers, the fetch policy, and the
    ///     environment that the API keys come from.
    ///   - sessionConfiguration: the configuration of the one `URLSession`
    ///     of the capability.
    ///   - resolver: the resolver of the address guard. A test gives a
    ///     stub, thus no lookup goes to the network.
    /// - Throws: the error of `OperationTool.init` when the schema of the
    ///   operations of `WebTool` cannot be fused.
    @discardableResult
    func withWeb(
        configuration: WebConfiguration,
        sessionConfiguration: URLSessionConfiguration,
        resolver: any HostResolver
    ) throws -> Self {
        let capability = try WebCapability(
            configuration: configuration, sessionConfiguration: sessionConfiguration, resolver: resolver)
        return withCapability(capability, replacing: { $0 is WebCapability })
    }

    /// Queues one MCP capability for each server of `servers`, in order —
    /// the verbs of each server under the noun that is the server's own
    /// name, `tools.<serverName>.<toolName>`. It is a short form of
    /// `withCapability(MCPCapability(server:))` called one time for each
    /// server, so the verbs render and each noun is owned as any other
    /// capability's are. No `tools.mcp` group exists: the model must not
    /// see the transport.
    ///
    /// **MCP is OFF by default.** A builder that never calls this renders
    /// no server group at all.
    ///
    /// The method awaits readiness, and it does not connect. eventplan.md:
    /// "Servers connect before `buildRegistry()`." The host connects each
    /// server first; this method waits for each one through
    /// `MCPServer.waitUntilReady()` and reads its catalog.
    ///
    /// A server whose name is a noun another registration owns — a server
    /// named `files` beside `withFiles(root:deniedPaths:folderWatch:)` — makes `buildRegistry()`
    /// fail, as for any other capability. When a tool of the server has the
    /// name of a verb under that noun, the two paths collide first, and the
    /// failure is `.duplicateName`. Otherwise the failure is
    /// `.duplicateNoun`.
    ///
    /// Each server is also recorded into ``serverPool``, so the host's
    /// `MCPServerPool.shutdownAll()` after the session sweep reaches it.
    ///
    /// In ``ToolMode/sandboxed`` mode, a server that connected over a
    /// `StdioServerProcess` makes `buildRegistry()` throw
    /// ``MultiToolBuilderError/Kind/notAvailable(mode:)``, named for the
    /// server. A server over HTTP or in memory registers in both modes.
    ///
    /// - Parameter servers: the servers the host connected, in the order
    ///   their groups render.
    /// - Throws: `MCPServerError.notReady(_:)` when a server is `.faulted`
    ///   or `.disconnected`, and so cannot reach `.ready` without a new
    ///   connect — see `MCPCapability.init(server:)`.
    @discardableResult
    public func withMCP(servers: [MCPServer]) async throws -> Self {
        for server in servers {
            withCapability(try await MCPCapability(server: server))
            await serverPool.add(server: server)
        }
        return self
    }

    /// Queues an operation tool of the host under the noun that the host
    /// gives. Each operation of `tool` becomes one verb,
    /// `tools.<noun>.<verb>`, and the verb name is the camelCase form of the
    /// op string: the op `get setting` under the noun `settings` is
    /// `tools.settings.getSetting`.
    ///
    /// Only the model view of `tool` (`modelOperationDescriptors`) becomes
    /// verbs. An operation that states `.graphQL` is in the GraphQL group of
    /// the noun only, so it is not a verb and not in the searchTools index. A
    /// hand-written `OperationDescriptor` that states no exposure is `.both`,
    /// so it is a verb. An `@Operation` always states its exposure.
    ///
    /// Multitool does not know the type of `tool`. The host keeps its own
    /// type; for example ACPAgent gives its `settings` tool under the noun
    /// `settings`. A call of a verb goes through the same registry and the
    /// same `runCode` path as a call of a verb of Multitool, so a check of
    /// the snippet sees it.
    ///
    /// The noun is owned, as for `withCapability(_:)`. A second
    /// registration under the noun — another call of this method, a
    /// capability, an `addGroup(named:_:)` call, a `register(noun:tool:)`
    /// call, or a standalone tool of that name — makes `buildRegistry()`
    /// fail. When a verb of the second registration has the name of a verb
    /// already under the noun, the failure is `.duplicateName`. Otherwise the
    /// failure is `.duplicateNoun`.
    ///
    /// The host can give the same instance as a top-level tool of the
    /// session too. Then a direct call of the top-level tool does not go
    /// through `runCode`.
    ///
    /// - Parameters:
    ///   - noun: the namespace the verbs render under. Must be a legal
    ///     TypeScript identifier; examined at `buildRegistry()`.
    ///   - tool: the operation tool of the host.
    @discardableResult
    public func withOperationTool(noun: String, tool: any OperationDescribing) -> Self {
        withCapability(OperationToolCapability(noun: noun, tool: tool))
    }

    /// Queues the `sessions` tool of the session under the noun `sessions`:
    /// each operation of `tool` becomes one verb, `tools.sessions.list`,
    /// `tools.sessions.show` and `tools.sessions.readInbox`.
    ///
    /// **Sessions is OFF by default.** A builder that never calls this
    /// renders no `tools.sessions` namespace.
    ///
    /// The host gives the same instance that is a top-level tool of the
    /// session (session.md MT-9, D76). A call of a verb goes through the
    /// registry and the `runCode` path, so the check of the snippet sees it; a
    /// direct call of the top-level tool does not.
    ///
    /// The noun is owned, as for ``withOperationTool(noun:tool:)``: a second
    /// registration under `sessions` makes `buildRegistry()` fail.
    ///
    /// - Parameter tool: The `sessions` tool of the session.
    @discardableResult
    public func withSessions(_ tool: SessionsTool) -> Self {
        withOperationTool(noun: SessionsTool.toolName, tool: tool)
    }

    /// Queues the `ask` tool of the session under the noun `ask`: each
    /// operation of `tool` becomes one verb, for example
    /// `tools.ask.confirm` for `confirm ask`.
    ///
    /// **Ask is OFF by default, and a host turns it on only when a person is
    /// present.** Call this only when the user presence of the session is not
    /// `.headless`, and give the same instance as a direct tool of the session.
    /// A builder that never calls this renders no `tools.ask` namespace, and a
    /// `tools.ask` call in a headless run gets the no-user hint (see
    /// ``AskToolHint``).
    ///
    /// The noun is owned, as for ``withOperationTool(noun:tool:)``: a second
    /// registration under `ask` makes `buildRegistry()` fail.
    ///
    /// - Parameter tool: The `ask` tool of the session.
    @discardableResult
    public func withAsk(_ tool: AskTool) -> Self {
        withOperationTool(noun: AskTool.toolName, tool: tool)
    }
}
