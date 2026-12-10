// swift-tools-version: 6.1
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

/// The name of the package under test, and the directory `..` holds.
private let productPackageName = "FoundationModelsMultitool"

/// The name of the FoundationModelsRouter dependency package.
private let routerDependencyName = "FoundationModelsRouter"

/// The name of the FoundationModelsMetadataRegistry dependency package.
private let metadataRegistryDependencyName = "FoundationModelsMetadataRegistry"

/// The name of the FoundationModelsExtras dependency package.
///
/// The root manifest links its core product for `ProcessRegistry`. This
/// manifest links its `Operations` product: the `@Operation` macro and
/// `OperationTool` that `Fixtures/IntegrationNotesOperationTool.swift` builds
/// the one real operation tool of this suite from. It also links the core
/// product for `TracedCall`, which
/// `Fixtures/IntegrationNestedGenerationTool.swift` opens its span with.
private let extrasDependencyName = "FoundationModelsExtras"

/// The MLX-backed model package a live `LiveModelLoader` is built over.
private let mlxPackage = "mlx-swift-lm"

/// SwiftPM manifest for the integration suite: the real-model scenarios, and
/// the live web tests that load no model (`Web/`, web.md § "Testing",
/// Level 2).
///
/// **Why this is a package of its own.** `swift test` at the repository root
/// must run the unit tests and nothing else, and it must do that structurally
/// rather than by convention. `swift test --filter`/`--skip` make separate
/// *runs* easy, but SwiftPM offers no manifest-level way to hold a target out
/// of the default run, so a bare `swift test` would still start the real-model
/// suite — 12 to 15 minutes locally. A package the root manifest never names
/// is invisible to the root's `swift test`, so the split is a property of the
/// build graph rather than of anyone's memory.
///
/// **The environment rule.** The predecessor of this suite read an opt-in
/// environment variable to decide if it ran. Then a green run that measured
/// nothing looked the same as a green run that measured everything. Thus a
/// test here never reads the environment to decide if it runs, and no test
/// may start to do so. A test can read a value from the environment as
/// configuration when the test always runs.
///
/// There is one exception, by the user's decision of 2026-09-26 (final,
/// web.md § "Testing", Level 2): each of the six keyed live tests of
/// `Web/KeyedProviderLiveTests.swift` runs only when its API key (or
/// `SEARXNG_URL`) is set. When the key is not set, the test is skipped, not
/// failed, and the skip comment names the variable. This is a written
/// exception to the review rule `test-integrity/test-partitioning`, for these
/// six tests only. `Web/Support/LiveProviderSetting.swift` holds the one
/// enable condition, and `Web/LiveProviderSettingTests.swift` checks it with
/// no real key. No other test reads the environment to decide if it runs.
///
/// **The blocked provider rule.** By the user's decision of 2026-10-02 (card
/// `^vn1899e`, web.md § "Testing", Level 2): "If the provider blocks, we
/// managed to talk to it, didn't we." A block that the code recognizes (HTTP
/// 429, or a challenge page) proves that the request reached the provider.
/// Thus each live web search test passes on results, with the checks of the
/// hits, or on a recognized block, with the checks of what the code controls:
/// the correction reports each provider of the search in order, each blocked
/// provider with its kind of block, the correction ends with a next step of
/// the chain, and the result holds no hit. Each other
/// outcome fails. `Web/Support/BlockedProviderRule.swift` holds the one rule,
/// and `Web/BlockedProviderRuleTests.swift` checks it with no network. A block
/// is not a skip and not a known issue. The rule sends no second search,
/// does not change a time limit, and is not for the model scenarios.
///
/// **No test checks the speed of the machine.** By the user's decision of
/// 2026-10-01 (card `^tm4x2hp`, web.md § "Testing"): a time check in a test
/// uses an injected clock or an event, and never the real time that a step
/// took. No test has a `.timeLimit`, and no test waits on a sleep, a clock or
/// a poll: each wait ends on an event. A test that cannot end shows as a hang,
/// and the person who runs the suite stops it. One wait stays on the real
/// clock, and it waits for no fact: `Web/Support/LiveSearchSpacing.swift`
/// spaces the live requests to an external service, to avoid HTTP 429.
///
/// The two commands are:
///
///     swift test                                                  # unit tests
///     swift test --package-path IntegrationTests --no-parallel    # this suite
///
/// `--no-parallel` is not a preference. Every real-model scenario here queues behind
/// `liveProfileTurnstile`, which admits one live scenario at a time because
/// concurrent generation destroys grounding. Swift Testing runs suites
/// concurrently, so a parallel run makes the suites wait in that queue for a
/// long time, and a queued suite looks the same as a hang.
/// `LiveRouterFixture.swift` records the measurement.
/// The live web suites of `Web/` load no model and do not queue behind the
/// turnstile. For them, `--no-parallel` and `.serialized` on each suite keep
/// the request rate to each web provider low.
///
/// **The compile coupling this package owes CI.** While the suite was a target
/// of the root manifest, a broken integration test broke a plain
/// `swift build --build-tests` at the root, so it could never rot unnoticed
/// between real-model runs. A separate package ends that coupling: the root
/// build no longer compiles these files at all. `.github/workflows/ci.yml`
/// restores it — the unit job runs
/// `swift build --package-path IntegrationTests --build-tests` on **every**
/// run, whether or not the expensive suite executes. A build of this package
/// is cheap; only the run is expensive. Do not drop that step.
///
/// **Why the dependency list below repeats the root manifest's.** A SwiftPM
/// manifest cannot import code from another manifest, and a package may only
/// name the products of packages it declares itself. The declarations are
/// therefore restated here rather than shared, and each URL and requirement
/// matches `../Package.swift` exactly — a mismatch is a resolution conflict,
/// not a second opinion. `../Package.swift` carries the reasoning behind each
/// one; this manifest carries only what SwiftPM needs to resolve them. The one
/// exception is `mlxPackage`: the root manifest does not declare it. Router
/// declares it on the same `stable` branch, and SwiftPM resolves the two
/// declarations as one package.
let package = Package(
    name: "FoundationModelsMultitoolIntegrationTests",
    // Commit to macOS 27 / FoundationModels v2, exactly as `../Package.swift`
    // does; a lower floor here would not resolve against it.
    platforms: [
        .macOS("27.0")
    ],
    dependencies: [
        .package(path: ".."),
        .package(url: "git@github.com:swissarmyhammer/\(routerDependencyName).git", branch: "main"),
        .package(url: "git@github.com:swissarmyhammer/\(metadataRegistryDependencyName).git", branch: "main"),
        .package(url: "git@github.com:swissarmyhammer/\(extrasDependencyName).git", branch: "main"),
        .package(url: "git@github.com:swissarmyhammer/\(mlxPackage).git", branch: "stable"),
    ],
    targets: [
        // M6.5a: the real-model suite — plan.md M6.5 + Testing strategy
        // "Integration tests". Each scenario outside `Web/` resolves a real
        // profile through `Router` and generates on the GPU, so this is the
        // target CI runs in a job of its own. The suites of `Web/` send real
        // web requests and load no model.
        //
        // The model pins and the Router discovery seams stand in this target
        // (`Support/LiveRouterFixture.swift`, `Support/RouterDiscoverySeams.swift`).
        //
        // `LiveModelLoader()` takes no downloader and no tokenizer loader, thus
        // the one MLX product here is the live-inference wiring that remains:
        // `MLXVLM`, for its model registry alone, as Router links it
        // (`../FoundationModelsRouter/Package.swift`). `MLXLMCommon`'s
        // `ModelFactoryRegistry` resolves its built-in trampolines with
        // `NSClassFromString`, so a checkpoint registered in `VLMModelFactory`
        // alone throws `unsupportedModelType` after paying for the whole
        // download unless that module is linked into the binary. This target
        // is the one target of the two packages that loads a real model, thus
        // the root manifest declares no MLX product.
        .testTarget(
            name: "FoundationModelsMultitoolIntegrationTests",
            dependencies: [
                .product(name: productPackageName, package: productPackageName),
                // The scripted MCP test server, a test-support product of the
                // root package — `../Package.swift`'s `testServerTargetName`.
                // A gated MCP scenario scripts its server in-process through
                // it.
                .product(name: "MCPTestServer", package: productPackageName),
                // The shared gate of the test support code, another test-support
                // product of the root package — `../Package.swift`'s
                // `testConcurrencyTargetName`. `liveProfileTurnstile` is one of
                // them, and it holds this target to one live scenario at a time.
                .product(name: "TestConcurrency", package: productPackageName),
                // The model-free half of this suite's own harness, a third
                // test-support product of the root package —
                // `../Package.swift`'s `scenarioGradingTargetName`. It carries
                // the fixture tools every scenario below mounts, their call
                // log, the readers over one run's record, the failure-mode
                // instrument and the grading rules. The root package grades
                // those rules on each commit; this target drives them against
                // a real model.
                .product(name: "ScenarioGrading", package: productPackageName),
                // The shared web test support, a fourth test-support product
                // of the root package — `../Package.swift`'s
                // `multitoolTestSupportTargetName`. The live web suites of
                // `Web/` call each web verb through its `WebVerbCall`, and
                // decode a `runCode` output through its `RunOutput`, the same
                // helpers that the unit tests use. Each scenario session states
                // the settle period and the corrective retry cap of its host
                // through its `FormerDefaults`.
                .product(name: "MultitoolTestSupport", package: productPackageName),
                // The `@Operation` macro and `OperationTool` — see
                // `extrasDependencyName`. The root package expands an
                // `OperationTool` into one verb for each operation, and the
                // suite that proves that with a real model builds its fixture
                // from this product.
                .product(name: "Operations", package: extrasDependencyName),
                // The core product of `extrasDependencyName`, for
                // `TracedCall`: the nested-generation fixture opens its span
                // and writes its enter record through it. Each scenario
                // session also states `DroppingPersonNoticeSink` from it: a
                // scenario has no person to show a notice to.
                .product(name: extrasDependencyName, package: extrasDependencyName),
                .product(name: routerDependencyName, package: routerDependencyName),
                .product(name: metadataRegistryDependencyName, package: metadataRegistryDependencyName),
                .product(name: "MLXVLM", package: mlxPackage),
            ],
            path: "Tests/FoundationModelsMultitoolIntegrationTests"
        )
    ]
)

// FoundationModelsRouter links llama.cpp through C++ modules, and a Swift
// target that imports a C++ module, directly or through a dependency, must
// build with C++ interoperability. Every target here reaches Router, so each
// non-plugin target takes the mode.
for target in package.targets where target.type != .plugin {
    target.swiftSettings = (target.swiftSettings ?? []) + [.interoperabilityMode(.Cxx)]
}
