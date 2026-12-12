// swift-tools-version: 6.1
// The swift-tools-version declares the minimum version of Swift required to build this package.

import Foundation
import PackageDescription

/// The name of this Swift package.
private let packageName = "FoundationModelsMultitool"

/// The git branch tracked by the `.package(url:branch:)` declaration for
/// `metadataRegistryDependencyName` below, and the branch that
/// `swissArmyHammerPackage(name:)` tracks.
///
/// The `mcpPackage` declaration below names it too. That dependency is a fork
/// this package follows on its `main` branch, and it does not go through the
/// helper — see `mcpPackage`.
private let mainBranch = "main"

/// The name of the FoundationModelsRouter dependency package.
///
/// The library target does not link it: FoundationModelsExtras owns tool
/// hosting (`extrasDependencyName`). `scenarioGradingTargetName` and the unit
/// test target link it for `TranscriptEvent` and `SubmissionID`, which stay
/// in Router.
private let routerDependencyName = "FoundationModelsRouter"

/// The name of the FoundationModelsMetadataRegistry dependency package.
///
/// It's wired as a remote dependency (`main` branch) the same way
/// `routerDependencyName` is — the registry is already consumable by URL
/// (`../FoundationModelsMetadataRegistry/Package.swift`'s own `main` is in
/// sync with `origin/main`), so no registry-side change is needed here.
/// It supplies `SearchableMetadata`/`MetadataSearcher` — the catalog-search
/// surface `SearchToolsTool`'s registry-backed selection tier (`SelectionTier`,
/// generalizing this package's own former `Librarian`) is built over —
/// linked by the library target and the unit test target below, and by the
/// integration test target of the nested package.
private let metadataRegistryDependencyName = "FoundationModelsMetadataRegistry"

/// The name of the FoundationModelsExtras dependency package.
///
/// It is wired as a remote dependency (`main` branch) the same way
/// `routerDependencyName` is. It carries the family's shared
/// `ProcessRegistry` — the table of live process-group leaders, and the
/// `atexit` sweep behind `ProcessRegistry.global` — which the shell
/// capability's `ShellRunner` registers each spawned child into. This package
/// held a copy of that type before; the copy is gone, thus every consumer in
/// the host process now shares one registry and one sweep.
///
/// It also owns tool hosting: `ToolContext`, `BackgroundTool`, `ToolMount`,
/// `ToolMounting`, `SubmissionBoundaryTool`, `LostRunError`, `ToolCallReport`,
/// `OperationEvent` and the `RunPlane` that mints each completion token. The
/// library target takes each of these from here, and not from Router. The
/// library target and the unit test target below both link the product.
///
/// The library target also links its `Operations` product: the `@Operation`
/// machinery of the family.
private let extrasDependencyName = "FoundationModelsExtras"

/// The name of the FoundationModelsCodeContext dependency package.
///
/// It is wired as a remote dependency (`main` branch) the same way
/// `routerDependencyName` is. CodeContext owns all tree-sitter work of the
/// package family: the parser, the grammars, and the read of the entities of
/// a source file. The git semantic diff calls its `CodeEntities` API and does
/// not parse. Thus this package links no parser and no grammar, and two
/// copies of a grammar cannot go out of step in one graph (git.md
/// § "Decisions", item 15). See `codeContextProducts`.
private let codeContextDependencyName = "FoundationModelsCodeContext"

/// The name of the FoundationModelsHooks dependency package.
///
/// It is wired as a remote dependency (`main` branch) the same way
/// `routerDependencyName` is. It carries the `SnapshotStore` that the
/// snapshots capability lists, takes and rolls back snapshots with, and
/// the task-local `HookSession.current` that gives each call its session key.
/// The host gives the same store to the `SnapshotHook` of the package, thus
/// the capability does not know about hooks. The package declares the same
/// exact `libgit2Package` version, thus SwiftPM resolves one copy. The
/// library target and the unit test target below both link the product.
private let hooksDependencyName = "FoundationModelsHooks"

/// The name of the FolderWatch dependency package.
///
/// It is wired as a remote dependency (`main` branch) the same way
/// `routerDependencyName` is. It is the one watcher of folder trees of the
/// package family: one FSEvents stream for all the folders of a watcher, a
/// marker that proves the stream, and the state "not watched" with its
/// reason. The change feed
/// of the `files` GraphQL endpoint reads its batches. It depends only on
/// swift-log, which `telemetryProducts` already links. The library target
/// links its `FolderWatch` product, and the unit test target links its
/// `FolderWatchTestSupport` product, which gives events with no stream of
/// the system. The `multitoolTestSupportTargetName` target links the
/// `FolderWatch` product for `TestFolderWatcher`, the one watcher of a test
/// process.
private let folderWatchDependencyName = "FolderWatch"

/// Base URL for packages published under the swissarmyhammer GitHub
/// organization — `routerDependencyName`, `metadataRegistryDependencyName`,
/// `extrasDependencyName`, `codeContextDependencyName`,
/// `hooksDependencyName` and `folderWatchDependencyName` are fetched from
/// here.
private let swissArmyHammerPackageOrgURL = "git@github.com:swissarmyhammer/"

/// Builds a `.package(url:branch:)` dependency for a package hosted under
/// `swissArmyHammerPackageOrgURL`, tracking `mainBranch`.
///
/// This is used for `routerDependencyName`,
/// `metadataRegistryDependencyName`, `extrasDependencyName`,
/// `codeContextDependencyName`, `hooksDependencyName` and
/// `folderWatchDependencyName`.
private func swissArmyHammerPackage(name: String) -> Package.Dependency {
    .package(url: "\(swissArmyHammerPackageOrgURL)\(name).git", branch: mainBranch)
}

/// The child-process package the shell capability spawns commands with.
///
/// `ShellRunner` imports its `Subprocess` module: it starts a command and reads
/// its output.
/// The package stands under the `swiftlang` organization — the former
/// `apple/swift-subprocess` path answers 404.
private let subprocessPackage = "swift-subprocess"

/// The products of `subprocessPackage`, linked by the library target and the
/// unit test target below.
///
/// The shell capability is the one consumer. `mcpProducts` below groups its
/// own products the same way.
private let shellProducts: [Target.Dependency] = [
    .product(name: "Subprocess", package: subprocessPackage)
]

/// The Model Context Protocol wire library the MCP capability speaks through.
///
/// eventplan.md § "Consolidation of the siblings" moves the FoundationModelsMCP
/// package into this one as `Capabilities/MCP`. The ported files — `MCPServer`,
/// `StdioServerProcess`, the `SchemaConverter` / `GeneratedContentCodec` pair,
/// `ToolContentRenderer`, and the `ToolCatalog` — are
/// written over this package's `MCP` module: its `Client`, its `Transport`,
/// and its `Tool` / `Value` wire types.
///
/// **A fork.** The package comes from `swissarmyhammer/swift-sdk`. That
/// repository is this organization's fork of `modelcontextprotocol/swift-sdk`.
/// Upstream writes the module and each type above. The fork adds no module and
/// changes no name, thus each ported file stays the same.
///
/// The fork exists for corrections that upstream does not carry. Three
/// examples:
///
/// - Card `^qba8j6x`: the upstream `HTTPClientTransport` keeps one
///   `lastEventID` for all of its SSE streams together. Thus a stream that
///   connects again asks the server for the events of a different stream. No
///   test of this package protects this correction.
/// - Card `^m9d5xdd`: the upstream `StatefulHTTPServerTransport` loses a
///   message that the server sends before the client opened its event stream,
///   also a question of a call. Thus the call waits with no end. Two tests
///   fail with that transport:
///   `LoopbackHTTPServerTests.aMessageBeforeTheEventStreamReachesTheClient`
///   and `MCPElicitationTests.aQuestionBeforeTheEventStreamReachesTheClient`.
/// - Card `^t939ret` (fork commit 7a21046): in upstream, a `disconnect()` of an
///   `HTTPClientTransport` during a send stops the process with an exception
///   of Foundation. The fork closes the session only after the last send, and
///   `HTTPClientTransport`, `StdioTransport` and `InMemoryTransport` refuse a
///   `connect()` after their `disconnect()` with `MCPError.connectionClosed`.
///   `MCPServer` gives that refusal to a host as
///   `MCPServerError.transportClosed`. The tests of `SecondConnectTests` fail
///   with upstream.
///
/// The log of the fork is the full list. Before the dependency goes back to
/// `modelcontextprotocol`, compare the fork with upstream: run
/// `git log upstream/main..main` in the fork. Upstream must carry the change
/// of each commit there. No test reads the URL of this dependency.
///
/// The helper above does not fit it. `swissArmyHammerPackage(name:)`
/// builds the `git@github.com:` URL of the five packages this organization
/// develops. This one is a public fork, and it keeps the HTTPS URL it always
/// had, thus a machine with no SSH key resolves it. The organization name is
/// the whole change from the upstream URL.
///
/// The sdk depends on `swift-log` for its own logging. Its `Transport`
/// protocol requires a `Logging.Logger` property. This package declares
/// `swift-log` itself — see `loggingPackage`.
private let mcpPackage = "swift-sdk"

/// The products of `mcpPackage`, linked by the library target and the unit
/// test target below.
///
/// The MCP capability is the one consumer. `shellProducts` groups its own
/// products the same way.
private let mcpProducts: [Target.Dependency] = [
    .product(name: "MCP", package: mcpPackage)
]

/// The logging API package (apple/swift-log).
///
/// The OpenTelemetry design of 2026-09-28: a library of the family uses the
/// telemetry APIs only — `swift-distributed-tracing`, `swift-log` and
/// `swift-metrics`. It links no backend and it bootstraps none. An executable
/// depends on `swift-otel` and bootstraps the exporters. Until one does, each
/// logger writes through the default handler of swift-log, and each metric
/// does nothing. `PackageManifestTests` reads this manifest and fails when a
/// library target links a `swift-otel` product.
///
/// `Tracing` is not declared here. It reaches the library target through
/// FoundationModelsExtras, which links it for the tool span. The version floor
/// is the floor that Extras states, thus the two packages resolve one version.
private let loggingPackage = "swift-log"

/// The metrics API package (apple/swift-metrics). See `loggingPackage` for
/// the API-only rule. The version floor is the floor that Extras states.
private let metricsPackage = "swift-metrics"

/// The products of `loggingPackage` and `metricsPackage`, linked by the
/// library target below.
///
/// `MultitoolTelemetry` holds the log label, the log metadata keys, the metric
/// names and the dimension keys that these APIs carry. `shellProducts`,
/// `mcpProducts` and `webProducts` group their own products the same way.
private let telemetryProducts: [Target.Dependency] = [
    .product(name: "Logging", package: loggingPackage),
    .product(name: "Metrics", package: metricsPackage),
]

/// The products that the unit test target uses to read back the telemetry of
/// the library target.
///
/// `TelemetryTestSupport` is the test helper of FoundationModelsExtras.
/// `TelemetryCapture` gives a test an in-memory tracer, log handler and
/// metrics factory for the task of the test. It bootstraps the logging system
/// one time for each process. Thus no code of the unit test target calls
/// `LoggingSystem.bootstrap`. `Logging` gives the suites the `Logger.Metadata`
/// type. `TelemetryTestSupport` itself gives them the
/// `TelemetryCapture.LogRecord` type of each log record. `MetricsTestKit` gives
/// them the `TestMetrics` factory of the capture, and its `TestCounter` and
/// `TestTimer` types. A library target does not link these products.
private let telemetryTestProducts: [Target.Dependency] = [
    .product(name: "TelemetryTestSupport", package: extrasDependencyName),
    .product(name: "Logging", package: loggingPackage),
    .product(name: "MetricsTestKit", package: metricsPackage),
]

/// The time-sortable identifier package (yaslab/ULID.swift).
///
/// FoundationModelsExtras declares `ElicitationRequest.elicitationId` as a
/// `ULID`, thus the library target makes a `ULID` for each elicitation it
/// raises (`MultiTool+SandboxGlobals.swift` and
/// `MCPServer+Elicitation.swift`). Router re-exported this module before, and
/// the library does not depend on Router now. Thus the library target links
/// the product itself. The version floor is the floor that Extras states.
private let ulidPackage = "ULID.swift"

/// The products of `ulidPackage`, linked by the library target below.
///
/// `shellProducts`, `mcpProducts` and `webProducts` group their own products
/// the same way.
private let ulidProducts: [Target.Dependency] = [
    .product(name: "ULID", package: ulidPackage)
]

/// The HTML parser package the web capability reads pages with.
///
/// web.md § "Decisions", item 1, selects it. SwiftSoup is pure Swift, has an
/// MIT license, and parses HTML5 into a DOM that CSS selectors can query.
/// Foundation `XMLDocument` with `.documentTidyHTML` needs no new dependency,
/// but its tidy step is not an HTML5 parser, and it changes or drops modern
/// markup. `HTMLMarkdown` walks the SwiftSoup DOM, and the search providers
/// that read a results page use its selectors.
///
/// The version is a floor at the release that was current when the dependency
/// was added. SwiftSoup follows semantic versions, thus a floor takes each
/// compatible release.
private let htmlParserPackage = "SwiftSoup"

/// The products of `htmlParserPackage`, linked by the library target below.
///
/// The web capability is the one consumer. `shellProducts` and `mcpProducts`
/// group their own products the same way.
private let webProducts: [Target.Dependency] = [
    .product(name: "SwiftSoup", package: htmlParserPackage)
]

/// The libgit2 package that the git capability reads repositories with.
///
/// git.md § "Decisions", item 10, selects it. The package compiles libgit2
/// from C source as a SwiftPM target, thus there is no binary artifact and no
/// host setup. The code calls the C API directly through the `libgit2`
/// module. There is no Swift wrapper package between them.
///
/// **Each package of one host app that declares `swift-libgit2` must use the
/// same URL and the same exact version.** Thus SwiftPM resolves one copy. Two
/// exact versions that are not equal do not resolve. A second libgit2 package
/// stops the build, because two packages cannot declare a target with the same
/// name `libgit2` — the first spike of git.md found this with SwiftGitX. The
/// other packages are `hooksDependencyName` and FoundationModelsMarketplaces,
/// which has the marketplace code. Thus a change of the version here needs the
/// same change in each of them.
private let libgit2Package = "swift-libgit2"

/// The products of `libgit2Package`, linked by the library target and by the
/// `multitoolTestSupportTargetName` target below.
///
/// The git capability is the one consumer in the library. In the test
/// support code, `TemporaryGitRepository` builds the repository of a test
/// with it. `shellProducts`, `mcpProducts` and `webProducts` group their own
/// products the same way.
private let gitProducts: [Target.Dependency] = [
    .product(name: "libgit2", package: libgit2Package)
]

/// The products of `codeContextDependencyName`, linked by the library target
/// and the unit test target below.
///
/// The git semantic diff is the one consumer in the library: the code plugin
/// gets the entities of each source file from `CodeEntities`, and each plugin
/// hashes its entities with `CodeEntities.contentHash(_:)`. The unit test
/// target imports the module to compare the code plugin with `CodeEntities`.
/// `shellProducts`, `mcpProducts` and `webProducts` group their own products
/// the same way.
private let codeContextProducts: [Target.Dependency] = [
    .product(name: codeContextDependencyName, package: codeContextDependencyName)
]

/// The YAML package that the YAML plugin of the git semantic diff reads and
/// writes YAML with (jpsim/Yams).
///
/// The Rust plugin (`yaml.rs` in `swissarmyhammer-sem`) parses with
/// serde_yaml_ng, which runs libyaml 0.2.5 (the unsafe-libyaml port) for its
/// parser and its emitter. The content hash of a YAML key is the hash of the
/// text that this emitter writes, thus the Swift port must run the same
/// libyaml. Yams carries that libyaml as its C target `CYaml`, and the YAML
/// plugin calls the libyaml C API through the `CYaml` module. The plugin does
/// not use the Swift API of Yams: its emitter always marks a scalar tag as
/// implicit (a `!Ref Foo` value loses its tag), and its duplicate-key test is
/// not the test of serde_yaml_ng. The one difference between the two libyaml
/// copies (a scalar above U+FFFF is printable only in unsafe-libyaml) has a
/// local work-around in `YAMLEmitter.swift`.
///
/// **The version must stay equal to the version in FoundationModelsExtras.**
/// That package declares the same URL with the same exact version, thus
/// SwiftPM resolves one copy. `6.2.2` is the newest tag. No new package enters
/// the dependency graph.
private let yamlPackage = "Yams"

/// The TOML parser package that the TOML plugin of the git semantic diff
/// reads TOML with (dduan/TOMLDecoder).
///
/// The Rust plugin (`toml_plugin.rs` in `swissarmyhammer-sem`) parses with
/// the `toml` crate 1.1.2, which reads TOML 1.1.0. Foundation has no TOML
/// parser. TOMLDecoder reads TOML 1.1.0 too; it is pure Swift, it has no
/// dependency, and `0.4.5` is its newest tag (July 2026). The pin is exact,
/// because the golden tests compare each parse with the Rust crate.
private let tomlPackage = "TOMLDecoder"

/// The GraphQL engine package: the parser, the validator and the executor
/// (GraphQLSwift/GraphQL).
///
/// The snapshots graph and the sessions tool of the library run on the
/// GraphQL toolkit of FoundationModelsExtras. Extras does not re-export the
/// engine, and a target can link only a product of a package that its own
/// manifest declares, thus this manifest declares it.
///
/// **The URL and the version floor must stay equal to those of
/// FoundationModelsExtras.** The URL keeps the package identity one, thus
/// SwiftPM resolves one copy. `PackageManifestTests` reads both.
private let graphQLPackage = "GraphQL"

/// The schema builder package that makes a GraphQL schema from Swift types
/// (GraphQLSwift/Graphiti). See `graphQLPackage` for why this manifest
/// declares it, and for the rule that its URL and floor equal those of
/// FoundationModelsExtras.
private let graphitiPackage = "Graphiti"

/// The products of `graphQLPackage` and `graphitiPackage`, linked by the
/// library target below.
///
/// The snapshots graph and the sessions tool are the consumers.
/// `shellProducts`, `mcpProducts` and `webProducts` group their own products
/// the same way.
private let graphQLProducts: [Target.Dependency] = [
    .product(name: "GraphQL", package: graphQLPackage),
    .product(name: "Graphiti", package: graphitiPackage),
]

/// The products of `yamlPackage` and `tomlPackage`, linked by the library
/// target below.
///
/// The YAML and TOML plugins of the git semantic diff are the consumers.
/// `shellProducts`, `mcpProducts` and `webProducts` group their own products
/// the same way.
private let dataFormatProducts: [Target.Dependency] = [
    .product(name: "Yams", package: yamlPackage),
    .product(name: "TOMLDecoder", package: tomlPackage),
]

/// The name of the scripted MCP test server library target, and of the
/// product that exports it.
///
/// **Test support, declared as a product.** The MCP suites run against a
/// scripted `MCP.Server` (`ScriptedServer`), ported from
/// `../FoundationModelsMCP/Sources/MCPTestServer/`. It stands under
/// `Tests/Support/` because no shipped target links it: the library target
/// above never depends on it. It is a product all the same, because
/// `IntegrationTests/Package.swift` is a separate package that reaches this
/// one through `.package(path: "..")`, and a package can import the products
/// of another package only — never its targets. The unit test target below
/// links it as a target.
private let testServerTargetName = "MCPTestServer"

/// The name of the shared test-support concurrency library, and of the product
/// that exports it.
///
/// **Test support, declared as a product**, for the same reason as
/// `testServerTargetName`. It carries `ConcurrencyGate` — the actor that
/// holds one shared resource to one user at a time. Two callers share it, and
/// they stand in two packages: `LoopbackHTTPServer` in `testServerTargetName`
/// below, and `liveProfileTurnstile` in the nested `IntegrationTests` package.
/// Each one held a gate of its own before, and the two were the same actor with
/// two sets of names. It also carries `WaitList`, the list of open waits that
/// a cancel also ends, which the gate, the test support targets and the unit
/// test target share.
///
/// A target of its own, and not a file of `testServerTargetName`: that target
/// is the scripted MCP server and it links the `MCP` product, while a gate over
/// a resident model profile has nothing to do with MCP. This target links
/// nothing.
private let testConcurrencyTargetName = "TestConcurrency"

/// The name of the shared gated-scenario grading library, and of the product
/// that exports it.
///
/// **Test support, declared as a product**, for the same reason as
/// `testServerTargetName`. It carries the model-free half of the gated
/// scenario suite: the fixture tools a scenario mounts, the log those tools
/// record into, the readers over one run's record, the failure-mode
/// instrument, and the grading rules. Every one of them reads plain values, so
/// the unit test target below grades them on each commit, while the nested
/// `IntegrationTests` package drives the same rules against a real model.
///
/// The two halves used to be one file. `ScenarioRunner.swift` in the nested
/// package held the grading beside the live-model driving, so 50 tests that
/// need no model ran only when a person opted into a 14-minute suite.
///
/// A target of its own, and not a file of `testServerTargetName`: that target
/// is the scripted MCP server. This one links Router — for `TranscriptEvent`
/// and `SubmissionID`, which stay in Router, and for `ToolContext` and
/// `BackgroundRun`, which Router re-exports from FoundationModelsExtras — and
/// the metadata registry, for `Selection`. It does not link the library
/// target, because no file of it names a symbol of this package.
private let scenarioGradingTargetName = "ScenarioGrading"

/// The name of the shared test-support library that reads the `internal`
/// symbols of the library target, and of the product that exports it.
///
/// **Test support, declared as a product**, for the same reason as
/// `testServerTargetName`. The unit test target and the live web suites of the
/// nested `IntegrationTests` package use the same helpers: `RunOutput`, the
/// decode of a `runCode` output; `WebVerbCall`, the one call of each web verb;
/// `WebPageHead`, the value of each page of the goal snippet of web.md;
/// `TemporaryGitRepository`, the git repository of one test, which the git
/// suites of both packages make with libgit2; and
/// `Sequence.mappedInOrder(by:)`, the map of a sequence with an asynchronous
/// transform, one element at a time. A package can import the
/// products of another package only, thus a helper that both of them read
/// must stand in a product.
/// Before this target, the nested package held a copy of each one.
///
/// A target of its own, and not a file of `scenarioGradingTargetName`: that
/// target links Router and no target of this package. The helpers here name
/// the `internal` web verbs, thus this target links the library target and
/// reads it with `@testable import`. It also links `gitProducts`, because
/// `TemporaryGitRepository` calls the libgit2 C API to build its repository,
/// and the `folderWatchDependencyName` product, because `TestFolderWatcher`
/// is the one folder watcher of a test process.
/// Each consumer reads this target with `@testable import` too, because a
/// helper whose signature names an `internal` type of the library cannot be
/// `public`. SwiftPM builds each target with testability in a debug build,
/// and each test build is a debug build.
private let multitoolTestSupportTargetName = "MultitoolTestSupport"

/// The name of the stdio executable over `testServerTargetName`, and of the
/// product that exports it.
///
/// **Test support, declared as a product** for the same reason as
/// `testServerTargetName`: a test that cannot script a server in-process
/// spawns this binary through `StdioServerProcess` and talks to it over
/// stdio. `main.swift` alone — it parses `--mode`, registers the tool set
/// that mode names, and serves until the connection closes.
private let testServerExecutableName = "mcp-test-server"

/// The name of the executable that runs the git verbs, the files glob and
/// grep, and a snapshot list with no `git` program.
///
/// **Test support, and not a product.** `GitNoProgramTests` starts this
/// binary as a child process with an empty `PATH` and a bad `DEVELOPER_DIR`,
/// because a test can not change the `PATH` of the test process: the suites
/// run in parallel. The test finds the binary beside the test bundle, as it
/// finds `testServerExecutableName`. No other package starts it, thus no
/// product exports it. It links the library target and
/// `multitoolTestSupportTargetName`, and reads both with `@testable import`,
/// for the same reason as the unit test target.
private let gitNoProgramProbeExecutableName = "GitNoProgramProbe"

/// The name of the executable that starts shell commands while its own
/// process exits.
///
/// **Test support, and not a product.** `ShellExitRaceTests` starts this
/// binary as a child process, because only a process that exits can show
/// what a spawn does during the exit, and the test process must not exit.
/// In one mode the probe runs a command on each path of a run and counts its
/// open descriptors, and then starts one more command from an `atexit`
/// handler that runs after the exit handlers of swift-subprocess. In the
/// other mode it holds an admitted run before its spawn, and lets it go on at
/// the start of the exit. The test finds the binary beside the test bundle,
/// as it finds `testServerExecutableName`. No other package starts it, thus
/// no product exports it. It links the library target and
/// `multitoolTestSupportTargetName`, and reads both with `@testable import`,
/// for the same reason as the unit test target, and the
/// `extrasDependencyName` product for `ToolContext`.
private let shellExitProbeExecutableName = "ShellExitProbe"

/// The `Sources/` subdirectory prefix used by every source target's `path`
/// below.
private let sourcesPath = "Sources/"

/// The `Tests/` subdirectory prefix used by every test target's `path`
/// below.
private let testsPath = "Tests/"

/// The `Tests/Support/` subdirectory prefix used by the seven test-support
/// targets (`testServerTargetName`, `testConcurrencyTargetName`,
/// `scenarioGradingTargetName`, `multitoolTestSupportTargetName`,
/// `testServerExecutableName`, `gitNoProgramProbeExecutableName`,
/// `shellExitProbeExecutableName`) below. A target of
/// test support is not a test target, so it cannot stand under
/// `Tests/<Name>Tests`, and it is not shipped, so it does not stand under
/// `Sources/`.
private let testSupportPath = "\(testsPath)Support/"

/// SwiftPM manifest for FoundationModelsMultitool.
///
/// A code-mode tool over the system FoundationModels and JavaScriptCore
/// frameworks. The library takes tool hosting from FoundationModelsExtras and
/// does not depend on FoundationModelsRouter. Only the test support code and
/// the test target link Router.
///
/// **This manifest declares no integration test target, and that is the whole
/// unit/integration split.** The integration suite — the real-model scenarios
/// and the live web tests — is its own package,
/// `IntegrationTests/Package.swift`, which depends on this one by path. So
/// `swift test` here runs the unit tests and nothing else — not because a
/// person remembered a flag, and not because an environment variable was left
/// unset, but because SwiftPM cannot see a target this manifest does not
/// declare. The integration suite runs under
/// `swift test --package-path IntegrationTests --no-parallel`.
let package = Package(
    name: packageName,
    // Commit to macOS 27 / FoundationModels v2; no pre-27 fallback.
    platforms: [
        .macOS("27.0")
    ],
    products: [
        .library(
            name: packageName,
            targets: [packageName]
        ),
        // Test support. Consumed by `IntegrationTests/Package.swift`, which
        // can import products only — see `testServerTargetName`.
        .library(
            name: testServerTargetName,
            targets: [testServerTargetName]
        ),
        // Test support. Consumed by `IntegrationTests/Package.swift`, for the
        // same reason as the product above — see `testConcurrencyTargetName`.
        .library(
            name: testConcurrencyTargetName,
            targets: [testConcurrencyTargetName]
        ),
        // Test support. Consumed by `IntegrationTests/Package.swift`, for the
        // same reason as the two products above — see
        // `scenarioGradingTargetName`.
        .library(
            name: scenarioGradingTargetName,
            targets: [scenarioGradingTargetName]
        ),
        // Test support. Consumed by `IntegrationTests/Package.swift`, for
        // the same reason as the three products above — see
        // `multitoolTestSupportTargetName`.
        .library(
            name: multitoolTestSupportTargetName,
            targets: [multitoolTestSupportTargetName]
        ),
        // Test support. The stdio binary a test spawns through
        // `StdioServerProcess` — see `testServerExecutableName`. A product,
        // so that `swift build --product mcp-test-server` names it and the
        // nested integration package can spawn what this package built.
        .executable(
            name: testServerExecutableName,
            targets: [testServerExecutableName]
        ),
    ],
    dependencies: [
        swissArmyHammerPackage(name: routerDependencyName),
        swissArmyHammerPackage(name: metadataRegistryDependencyName),
        swissArmyHammerPackage(name: extrasDependencyName),
        swissArmyHammerPackage(name: codeContextDependencyName),
        swissArmyHammerPackage(name: hooksDependencyName),
        swissArmyHammerPackage(name: folderWatchDependencyName),
        // The package of `shellProducts`. It stands under an organization of
        // its own, so the helper above does not fit it.
        //
        // The version is an EXACT pin, and it is the pin
        // `../FoundationModelsShelltool/Package.swift` states today. The shell
        // capability moves from that package into this one, so the two must
        // resolve the same version: a pre-release carries no compatible-range
        // promise, and a floor would let one package move alone.
        .package(url: "https://github.com/swiftlang/\(subprocessPackage).git", exact: "1.0.0-beta.1"),
        // The package of `mcpProducts` — see its documentation above for the
        // fork and the defects behind it.
        //
        // The `main` branch of the fork, and not a version tag. The corrections
        // of the fork land on that branch, and this package follows them
        // there. A tag cannot do that. Upstream releases this package, and a
        // tag of the fork would be one more release to cut for each
        // correction.
        //
        // The cost is that a branch carries no compatible-range promise, thus
        // `swift package update` moves this dependency to whatever the branch
        // holds that day. `Package.resolved` is what keeps the build the same
        // until then, because it pins one revision of the branch. To stop the
        // movement, change `branch: mainBranch` to `revision:` with the
        // revision that file names.
        .package(url: "https://github.com/swissarmyhammer/\(mcpPackage).git", branch: mainBranch),
        // The package of `webProducts` — see `htmlParserPackage`. It stands
        // under an organization of its own, so the helper above does not fit
        // it.
        .package(url: "https://github.com/scinfu/\(htmlParserPackage).git", from: "2.13.9"),
        // The package of `gitProducts` — see `libgit2Package`. It stands under
        // an organization of its own, so the helper above does not fit it.
        //
        // The version is an EXACT pin. Each package of one host app that
        // declares swift-libgit2 must use this URL and this exact version,
        // because the app must resolve one copy of libgit2.
        .package(url: "https://github.com/danielctull-forks/\(libgit2Package).git", exact: "1.9.7"),
        // The packages of `dataFormatProducts` — see `yamlPackage` and
        // `tomlPackage`. Each stands under an organization of its own, so the
        // helper above does not fit them. The Yams pin must stay equal to the
        // pin of FoundationModelsExtras.
        .package(url: "https://github.com/jpsim/\(yamlPackage).git", exact: "6.2.2"),
        .package(url: "https://github.com/dduan/\(tomlPackage).git", exact: "0.4.5"),
        // The package of `ulidProducts` — see `ulidPackage`. It stands under
        // an organization of its own, so the helper above does not fit it.
        .package(url: "https://github.com/yaslab/\(ulidPackage).git", from: "1.3.1"),
        // The packages of `telemetryProducts` — see `loggingPackage`. They
        // stand under an organization of their own, so the helper above does
        // not fit them.
        .package(url: "https://github.com/apple/\(loggingPackage).git", from: "1.15.1"),
        .package(url: "https://github.com/apple/\(metricsPackage).git", from: "2.11.0"),
        // The packages of `graphQLProducts` — see `graphQLPackage`. They stand
        // under an organization of their own, so the helper above does not
        // fit them. The URLs and the floors must stay equal to those of
        // FoundationModelsExtras.
        .package(url: "https://github.com/GraphQLSwift/\(graphQLPackage).git", from: "4.3.0"),
        .package(url: "https://github.com/GraphQLSwift/\(graphitiPackage).git", from: "3.1.0"),
    ],
    targets: [
        // Links `shellProducts` for the shell capability this library takes
        // over from `../FoundationModelsShelltool`, and `mcpProducts` for the
        // MCP capability it takes over from `../FoundationModelsMCP`, and
        // `webProducts` for the HTML parser of the web capability, and
        // `ulidProducts` for the identifier of each elicitation, and
        // `telemetryProducts` for the logging and metrics APIs, and
        // `gitProducts` for the libgit2 C API of the git capability, and
        // `codeContextProducts` for the code entities and the content hash of
        // its semantic diff, and `dataFormatProducts` for the YAML and TOML
        // parse of that diff, and the `hooksDependencyName` product for the
        // snapshot store and the session of the snapshots capability, and
        // `graphQLProducts` for the GraphQL schemas of the snapshots graph and
        // the sessions tool, and the `Operations` product of
        // `extrasDependencyName` for the operation machinery.
        //
        // It does NOT link Router. FoundationModelsExtras owns the tool
        // hosting — `ToolContext`, `BackgroundTool`, `ToolMount`,
        // `SubmissionBoundaryTool`, `LostRunError` and `RunPlane` — and the
        // library takes each one from there. No shipped target links Router.
        // `PackageManifestTests` reads this declaration and fails when Router
        // comes back.
        //
        // The library copies the folder `Resources/skills` into its bundle.
        // The folder is one layer root of skills: each child folder is one
        // skill. `BuiltinSkills.directory` gives its URL.
        .target(
            name: packageName,
            dependencies: [
                .product(name: metadataRegistryDependencyName, package: metadataRegistryDependencyName),
                .product(name: extrasDependencyName, package: extrasDependencyName),
                .product(name: "Operations", package: extrasDependencyName),
                .product(name: hooksDependencyName, package: hooksDependencyName),
                .product(name: folderWatchDependencyName, package: folderWatchDependencyName),
            ] + shellProducts + mcpProducts + webProducts + ulidProducts + telemetryProducts + gitProducts
                + codeContextProducts + dataFormatProducts + graphQLProducts,
            path: "\(sourcesPath)\(packageName)",
            resources: [
                .copy("Resources/skills")
            ]
        ),
        // The scripted MCP test server — see `testServerTargetName`. Links
        // `mcpProducts` for the sdk's `Server`, which is what it wraps.
        // `FlakyConnectTransport` names `Logging.Logger` because the
        // `Transport` protocol requires the property. The transport doubles
        // `WrappingTransport`, `SendReportingTransport` and
        // `ReceiveRecordingTransport` stand here too, and not in the unit
        // test target, because ACPAgent writes its MCP HTTP tests over them.
        //
        // It links `testConcurrencyTargetName` for the one gate
        // `LoopbackHTTPServer` holds the loopbacks of the process with, and
        // for the `WaitList` that ends each wait of `SendReportingTransport`.
        //
        // It links the library target above for one file:
        // `LargeCatalogSurface.swift` mounts the large catalog through
        // `MultiTool.Builder`, so that the two suites which measure a catalog
        // above the selection budget — one in each package — read one mount
        // rather than a copy each. A package can import the products of
        // another package only, so a mount both of them read must stand in a
        // product, and this is the product both of them already link. The edge
        // makes no cycle: the library target names no target of this package.
        // That file also imports the Extras product, because its default
        // server maker names `UserPresence.interactive` in a default argument
        // value, and `MCPServer` has no default for that argument.
        .target(
            name: testServerTargetName,
            dependencies: [
                .target(name: packageName),
                .target(name: testConcurrencyTargetName),
                .product(name: extrasDependencyName, package: extrasDependencyName),
            ] + mcpProducts,
            path: "\(testSupportPath)\(testServerTargetName)"
        ),
        // The shared gate of the test support code — see
        // `testConcurrencyTargetName`. It links nothing: the actor is written
        // over the standard library alone.
        .target(
            name: testConcurrencyTargetName,
            path: "\(testSupportPath)\(testConcurrencyTargetName)"
        ),
        // The model-free half of the gated scenario suite — see
        // `scenarioGradingTargetName`. It links Router, the metadata
        // registry, and of this package only `testConcurrencyTargetName`, for
        // the wait list that its waits share with the other test support.
        .target(
            name: scenarioGradingTargetName,
            dependencies: [
                .target(name: testConcurrencyTargetName),
                .product(name: routerDependencyName, package: routerDependencyName),
                .product(name: metadataRegistryDependencyName, package: metadataRegistryDependencyName),
            ],
            path: "\(testSupportPath)\(scenarioGradingTargetName)"
        ),
        // The helpers that the unit tests and the live web suites share — see
        // `multitoolTestSupportTargetName`. It links the library target,
        // `gitProducts` for the libgit2 calls of `TemporaryGitRepository`, and
        // the `folderWatchDependencyName` product for `TestFolderWatcher`,
        // the one folder watcher of a test process.
        .target(
            name: multitoolTestSupportTargetName,
            dependencies: [
                .target(name: packageName),
                .product(name: folderWatchDependencyName, package: folderWatchDependencyName),
            ] + gitProducts,
            path: "\(testSupportPath)\(multitoolTestSupportTargetName)"
        ),
        // The stdio entry point over the test server — see
        // `testServerExecutableName`. `main.swift` and nothing else.
        .executableTarget(
            name: testServerExecutableName,
            dependencies: [
                .target(name: testServerTargetName)
            ] + mcpProducts,
            path: "\(testSupportPath)\(testServerExecutableName)"
        ),
        // The probe that `GitNoProgramTests` starts with no `git` program —
        // see `gitNoProgramProbeExecutableName`. The `hooksDependencyName`
        // product again: the probe makes a `SnapshotStore` and binds a
        // `HookSession` for the snapshot list.
        .executableTarget(
            name: gitNoProgramProbeExecutableName,
            dependencies: [
                .target(name: packageName),
                .target(name: multitoolTestSupportTargetName),
                .product(name: hooksDependencyName, package: hooksDependencyName),
            ],
            path: "\(testSupportPath)\(gitNoProgramProbeExecutableName)"
        ),
        // The probe that `ShellExitRaceTests` starts — see
        // `shellExitProbeExecutableName`. It links the library target,
        // `multitoolTestSupportTargetName` for the names that it shares with
        // the test, and the `extrasDependencyName` product for `ToolContext`,
        // which makes the completion token of each run.
        .executableTarget(
            name: shellExitProbeExecutableName,
            dependencies: [
                .target(name: packageName),
                .target(name: multitoolTestSupportTargetName),
                .product(name: extrasDependencyName, package: extrasDependencyName),
            ],
            path: "\(testSupportPath)\(shellExitProbeExecutableName)"
        ),
        // `shellProducts` and `mcpProducts` again: `DependencyReachTests`
        // imports `Subprocess` and `MCP` directly, and this target declares
        // each product it imports, as it does for the two products above.
        // `telemetryTestProducts` gives the log read-back of the suites — see
        // its documentation. `codeContextProducts` again: `CodeParserPluginTests`
        // and the plugin suites import `FoundationModelsCodeContext` directly.
        // The `hooksDependencyName` product again: `SnapshotsCapabilityTests`
        // imports `FoundationModelsHooks` to make a store and bind a session.
        // `testServerTargetName` is the scripted server the MCP suites run
        // against; the executable over it is not a dependency, because a
        // test target cannot depend on an executable, and `swift test`
        // builds every target of the package regardless.
        .testTarget(
            name: "\(packageName)Tests",
            dependencies: [
                .target(name: packageName),
                .target(name: testServerTargetName),
                .target(name: testConcurrencyTargetName),
                .target(name: scenarioGradingTargetName),
                .target(name: multitoolTestSupportTargetName),
                .product(name: routerDependencyName, package: routerDependencyName),
                .product(name: metadataRegistryDependencyName, package: metadataRegistryDependencyName),
                .product(name: extrasDependencyName, package: extrasDependencyName),
                .product(name: hooksDependencyName, package: hooksDependencyName),
                .product(name: folderWatchDependencyName, package: folderWatchDependencyName),
                .product(name: "FolderWatchTestSupport", package: folderWatchDependencyName),
            ] + shellProducts + mcpProducts + telemetryTestProducts + codeContextProducts,
            path: "\(testsPath)\(packageName)Tests",
            resources: [
                // Golden files pinning `ToolAPIRenderer`'s rendered surface
                // (M2). Tests read these directly off disk via `#filePath`,
                // not `Bundle.module`; declared as a resource purely so
                // SwiftPM doesn't warn about an unhandled source-tree file.
                .copy("Goldens"),
                // Golden vectors that pin the files capability's edit match
                // ladder against the Rust `swissarmyhammer-edit-match` crate.
                // `EditMatchTests` loads these through `Bundle.module`.
                // The sibling `Fixtures/` directory must NOT get a resource
                // rule: it holds compiled `.swift` files, and a resource rule
                // would stop their compilation and break this target.
                .copy("FilesGoldens"),
                // A corpus of real-world MCP tool `inputSchema` documents, ported
                // from `../FoundationModelsMCP`. The `SchemaConverter` suites
                // load these through `Bundle.module`, as `EditMatchTests` loads
                // its goldens.
                .copy("MCPFixtures"),
                // Hand-written HTML pages and the markdown and text that
                // `HTMLMarkdown` must make from each one. `HTMLMarkdownTests`
                // loads these through `Bundle.module`, as `EditMatchTests`
                // loads its goldens.
                .copy("WebGoldens"),
                // Golden diffs that pin the code plugin of the git semantic
                // diff against the Rust `swissarmyhammer-sem` crate: for each
                // language and each case, a before file, an after file, and
                // the expected JSON that the Rust crate wrote.
                // `CodeParserPluginGoldenTests` loads these through
                // `Bundle.module`, as `EditMatchTests` loads its goldens.
                .copy("GitSemanticGoldens"),
            ]
        ),
    ]
)

// FoundationModelsRouter links llama.cpp through C++ modules, and a Swift
// target that imports a C++ module, directly or through a dependency, must
// build with C++ interoperability. Every target here reaches Router, so each
// non-plugin target takes the mode.
for target in package.targets where target.type != .plugin {
    target.swiftSettings = (target.swiftSettings ?? []) + [.interoperabilityMode(.Cxx)]
}
