import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsRouter
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The seconds argument a snippet gives the removed `wait()`. The call throws
/// before it reads the argument, thus the value has no effect.
private let removedWaitSecondsArgument = 1

/// A snippet that calls the removed `wait()` inside `try`, and returns the
/// message of the error it catches, or `"no-throw"`.
private let removedWaitCatchingSnippet = """
    try {
        await wait("no-such-token", \(removedWaitSecondsArgument));
        return "no-throw";
    } catch (error) {
        return String(error.message);
    }
    """

/// Phase-1 coverage for the five ambient sandbox globals — eventplan.md § "The
/// sandbox globals" and § "Async JavaScript"'s one-rule contract ("each call
/// that goes into Swift effects returns a promise… these calls are
/// synchronous: `help()` and `docs()`… and `notify()` / `progress()`").
///
/// Every background-run assertion drives a real `RunPlane` — a real
/// background run, a real settlement, a real elicitation reply — under an ambient
/// `ToolContext` the test owns, so what is exercised is the actual Router
/// surface rather than a stand-in for it.
@Suite("Sandbox globals", .ownsTemporaryDirectories)
struct SandboxGlobalsTests {
    // MARK: - Reachability and the promise-vs-sync contract

    @Test("each global that the globals page declares is a function in a fresh run")
    func eachDocumentedGlobalIsReachable() async throws {
        let names = documentedGlobalNames()
        try #require(!names.isEmpty)

        let output = try await runSnippet(
            """
            return \(jsArrayLiteral(of: names))
                .map(name => typeof name.split(".").reduce((owner, key) => owner[key], globalThis));
            """
        )

        let kinds = try RunOutput.decoded([String].self, from: output)
        #expect(kinds == Array(repeating: "function", count: names.count))
    }

    @Test("the globals are not discoverable entries — help() and the searchTools surface list none of them")
    func globalsAreNotDiscoverableEntries() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(CitiesTool()).buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(arguments: RunCodeArguments(code: "return help();"))

        let helpPaths = try RunOutput.decoded([String].self, from: output)
        #expect(helpPaths == ["getCities"])
        let surfacePaths = Set(registry.surface.entries.map(\.path))
        #expect(surfacePaths.isDisjoint(with: documentedGlobalNames()))
    }

    @Test("the run verbs return promises; notify, progress, help, and docs return plain values")
    func promiseVersusSynchronousContractHolds() async throws {
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            let context = stub.context

            let output = try await runSnippet(
                """
                return [
                    "status:" + typeof status().then,
                    "cancel:" + typeof cancel("no-such-token").then,
                    "notify:" + String(notify("a notice")),
                    "progress:" + String(progress("half way")),
                    "help:" + typeof help().then,
                    "docs:" + typeof docs("nothing").then,
                ];
                """,
                under: context
            )

            #expect(
                try RunOutput.decoded([String].self, from: output) == [
                    "status:function",
                    "cancel:function",
                    "notify:undefined",
                    "progress:undefined",
                    "help:undefined",
                    "docs:undefined",
                ]
            )
        }
    }

    // MARK: - Discovery: docs() carries the contract the description points at

    @Test("docs(\"globals\") reaches the snippet whole — no limit of runCode cuts the contract")
    func theGlobalsPageReachesTheSnippetWhole() async throws {
        let output = try await runSnippet("return docs(\"\(MultiTool.sandboxGlobalsDocsTopic)\");")

        #expect(try RunOutput.decoded(String.self, from: output) == MultiTool.sandboxGlobalsPage())
    }

    @Test("docs(name) resolves each ambient global on its own, returning that one's block alone")
    func docsResolvesEachAmbientGlobalByName() async throws {
        for name in documentedGlobalNames() {
            let output = try await runSnippet("return docs(\"\(name)\");")

            let block = try RunOutput.decoded(String.self, from: output)
            #expect(declaredFunctionNames(in: block) == [name])
        }
    }

    @Test("the globals page states which calls are awaited by declaring their return types")
    func theGlobalsPageStatesWhichCallsAreAwaited() {
        let page = MultiTool.sandboxGlobalsPage()

        for name in documentedGlobalNames() where !MultiTool.synchronousGlobalNames.contains(name) {
            #expect(declaredReturnType(of: name, in: page)?.hasPrefix("Promise<") == true)
        }
        for name in MultiTool.voidGlobalNames {
            #expect(declaredReturnType(of: name, in: page) == "void")
        }
        #expect(declaredReturnType(of: MultiTool.fullTextGlobalName, in: page) == "Promise<string>")
    }

    @Test("the globals page declares the exact fields a running background run really reports")
    func theGlobalsPageMatchesTheBackgroundRunItDocuments() async throws {
        let clock = ManualRunClock()
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil, runClock: clock) { stub in
            let context = stub.context
            // The run must still be going while the snippet reads it. Its gate
            // opens after the last check, before the session closes.
            try await withScriptedRun(on: context, clock: clock, progress: "step one") { _ in
                let output = try await runSnippet(
                    "return Object.keys((await status())[0]).sort();",
                    under: context
                )

                let observed = try RunOutput.decoded([String].self, from: output)
                let documented = try #require(declaredFields(of: "BackgroundRun", in: MultiTool.sandboxGlobalsPage()))
                #expect(documented == observed)
            }
        }
    }

    // MARK: - User presence: the same globals in each session

    /// For one user presence, the globals that the sandbox really installs
    /// and the globals that `docs("globals")` declares are the same set. The
    /// installed side is read at run time, and no list in this suite names
    /// it: each own function of `globalThis` that a new `JSContext` does not
    /// have, without `help`, `docs` and the removed `wait`, and each own
    /// function member of such a global as `name.member`. Each name has a
    /// `docs(name)` block that starts with `// <name>`. The preface tells a
    /// snippet to await each promise global. No global asks the user a
    /// question, thus the set is the same for each user presence.
    @Test(
        "for each user presence, the installed globals and the globals that docs declares are the same set",
        arguments: [UserPresence.headless, .interactive]
    )
    func installedGlobalsMatchTheDocumentedGlobals(presence: UserPresence) async throws {
        let page = MultiTool.sandboxGlobalsPage()
        let observed = try await installedGlobalsProbe(expecting: page, under: makeContext(userPresence: presence))
        let installed = Set(observed.installed)
        try #require(!installed.isEmpty)

        #expect(observed.pageIsServed)
        #expect(installed == Set(declaredFunctionNames(in: page)))
        #expect(observed.misnamedBlocks.isEmpty, "these docs(name) blocks do not start with their name")
        #expect(Set(awaitedNames(in: page)) == installed.subtracting(MultiTool.synchronousGlobalNames))
    }

    // MARK: - The two discriminators

    @Test("state and result never appear on one object — state is the run, result is the call")
    func stateAndResultNeverAppearOnOneObject() async throws {
        let clock = ManualRunClock()
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil, runClock: clock) { stub in
            let context = stub.context
            // The gate of `running` opens after the last check, before the
            // session closes.
            try await withScriptedRun(on: context, clock: clock, tool: "slow") { running in
                let finished = try await startScriptedRun(on: context, clock: clock, tool: "quick")
                await settle(finished, on: context)

                let output = try await runSnippet(
                    """
                    const shapes = [
                        await status("\(running.completionToken)"),
                        await status("\(finished.completionToken)"),
                        await status("no-such-token"),
                        await cancel("\(finished.completionToken)"),
                        await cancel("no-such-token"),
                        await cancel("\(running.completionToken)"),
                    ];
                    return shapes.map(shape => ["state" in shape, "result" in shape]);
                    """,
                    under: context
                )

                #expect(
                    try RunOutput.decoded([[Bool]].self, from: output) == [
                        [true, false],   // status() on a run that is going
                        [true, false],   // status() on a run that finished
                        [false, true],   // status() on a handle naming no run
                        [true, false],   // cancel() that arrived too late
                        [false, true],   // cancel() on a handle naming no run
                        [false, true],   // cancel() the canceler answered
                    ]
                )
            }
        }
    }

    // MARK: - status()

    @Test("status() with no argument lists each running run's token, op, and latest progress")
    func statusWithNoArgumentListsEveryRunningRun() async throws {
        let clock = ManualRunClock()
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil, runClock: clock) { stub in
            let context = stub.context
            try await withScriptedRun(on: context, clock: clock, progress: "downloading") { run in
                let output = try await runSnippet(
                    "return (await status()).map(row => [row.completionToken, row.op, row.latestProgress]);",
                    under: context
                )

                #expect(
                    try RunOutput.decoded([[String?]].self, from: output)
                        == [[run.completionToken, run.op, "downloading"]])
            }
        }
    }

    @Test("status(completionToken) reports a running run as running")
    func statusWithATokenReportsARunningRun() async throws {
        let clock = ManualRunClock()
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil, runClock: clock) { stub in
            let context = stub.context
            try await withScriptedRun(on: context, clock: clock, progress: "step one") { run in
                let output = try await runSnippet(
                    """
                    const row = await status("\(run.completionToken)");
                    return [row.state, row.completionToken, row.op, row.kind, row.latestProgress];
                    """,
                    under: context
                )

                #expect(
                    try RunOutput.decoded([String?].self, from: output) == [
                        "running", run.completionToken, run.op, "swiftTask", "step one",
                    ]
                )
            }
        }
    }

    @Test("status(completionToken) reports a run that waits for a permission request as running")
    func statusWithATokenReportsABlockedRunAsRunning() async throws {
        let clock = ManualRunClock()
        let runPlane = RunPlane(clock: clock, userPresence: .interactive)
        let context = makeContext(on: runPlane)
        try await withScriptedRun(on: context, clock: clock) { run in
            await runPlane.openPermissionRequest(ULID(), runToken: run.completionToken)

            let output = try await runSnippet(
                """
                const row = await status("\(run.completionToken)");
                return [row.state, row.completionToken];
                """,
                under: context
            )

            #expect(try RunOutput.decoded([String].self, from: output) == ["running", run.completionToken])
        }
    }

    @Test("status(completionToken) reports a finished run as complete, with its terminal outcome")
    func statusWithATokenReportsAFinishedRun() async throws {
        let clock = ManualRunClock()
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil, runClock: clock) { stub in
            let context = stub.context
            let run = try await startScriptedRun(on: context, clock: clock)
            await settle(run, on: context)

            let output = try await runSnippet(
                """
                const row = await status("\(run.completionToken)");
                return [row.state, row.completionToken, row.detail, row.outcome];
                """,
                under: context
            )

            #expect(
                try RunOutput.decoded([String?].self, from: output) == [
                    "complete", run.completionToken, "scripted-terminal-detail", "succeeded",
                ]
            )
        }
    }

    @Test("status(completionToken) reports a run that failed as error, and outcome says why")
    func statusWithATokenReportsAFailedRun() async throws {
        let clock = ManualRunClock()
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil, runClock: clock) { stub in
            let context = stub.context
            let run = try await startScriptedRun(on: context, clock: clock, failing: true)
            await settle(run, on: context)

            let output = try await runSnippet(
                """
                const row = await status("\(run.completionToken)");
                return [row.state, row.completionToken, row.outcome];
                """,
                under: context
            )

            #expect(
                try RunOutput.decoded([String?].self, from: output) == [
                    "error", run.completionToken, OperationOutcome.failed.rawValue,
                ]
            )
        }
    }

    @Test("status(completionToken) reports an unknown token as a safe no-op, never a throw")
    func statusWithAnUnknownTokenIsASafeNoOp() async throws {
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            let context = stub.context

            let output = try await runSnippet(
                """
                const row = await status("no-such-token");
                return [row.result, row.completionToken];
                """,
                under: context
            )

            #expect(try RunOutput.decoded([String].self, from: output) == ["unknown", "no-such-token"])
        }
    }

    // MARK: - The removed wait()

    @Test("a snippet that calls wait() in a session gets the repair text: return the token, and the shared pending text")
    func waitInASessionGivesTheRepairText() async throws {
        let clock = ManualRunClock()
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil, runClock: clock) { stub in
            let context = stub.context
            try await withScriptedRun(on: context, clock: clock) { run in
                let output = try await runSnippet(removedWaitCatchingSnippet, under: context)

                let message = try RunOutput.decoded(String.self, from: output)
                #expect(message == "\(MultiTool.removedWaitGlobalName): \(SandboxGlobalError.waitRemoved.description)")
                #expect(message.contains(PendingRunEnvelope.pendingWorkInstruction))
                // The call holds nothing: the run it names is still going.
                #expect(await context.backgroundRuns().map(\.completionToken) == [run.completionToken])
            }
        }
    }

    @Test("a snippet that calls wait() with no session gets the same repair text, not the no-session text")
    func waitWithoutASessionGivesTheSameRepairText() async throws {
        let output = try await runSnippet(removedWaitCatchingSnippet)

        let message = try RunOutput.decoded(String.self, from: output)
        #expect(message == "\(MultiTool.removedWaitGlobalName): \(SandboxGlobalError.waitRemoved.description)")
        #expect(!message.contains(SandboxGlobalError.noSession.description))
    }

    @Test("an uncaught wait(\"t\", 1) fails the snippet with the repair text, not a ReferenceError")
    func uncaughtWaitFailsWithTheRepairText() async throws {
        let output = try await runSnippet("return await wait(\"t\", \(removedWaitSecondsArgument));")

        #expect(output.contains(SandboxGlobalError.waitRemoved.description))
        #expect(output.contains(RepairDirective.repairSnippet.closingLine))
        #expect(!output.contains("ReferenceError"))
    }

    @Test("the globals page and docs(\"wait\") declare no wait global")
    func theGlobalsPageDeclaresNoWait() {
        #expect(!MultiTool.sandboxGlobalsPage().contains("\(MultiTool.removedWaitGlobalName)("))
        #expect(MultiTool.sandboxGlobalsDocumentation(for: MultiTool.removedWaitGlobalName) == nil)
    }

    // MARK: - cancel()

    @Test("cancel() returns the canceler's honest outcome, verbatim")
    func cancelReturnsTheHonestOutcome() async throws {
        let clock = ManualRunClock()
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil, runClock: clock) { stub in
            let context = stub.context
            // The cancel does not end the body on the gate. The gate opens
            // after the last check, before the session closes.
            try await withScriptedRun(on: context, clock: clock) { run in
                let output = try await runSnippet(
                    """
                    const outcome = await cancel("\(run.completionToken)");
                    return [outcome.result, outcome.completionToken, outcome.outcome];
                    """,
                    under: context
                )

                #expect(
                    try RunOutput.decoded([String].self, from: output) == [
                        "cancelled", run.completionToken, scriptedRunCancelOutcome.rawValue,
                    ]
                )
            }
        }
    }

    @Test("cancel() on a run that already finished reports the retained terminal event, not an unknown token")
    func cancelOnAFinishedRunReportsItsTerminalEvent() async throws {
        let clock = ManualRunClock()
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil, runClock: clock) { stub in
            let context = stub.context
            let run = try await startScriptedRun(on: context, clock: clock)
            await settle(run, on: context)

            let output = try await runSnippet(
                """
                const outcome = await cancel("\(run.completionToken)");
                return [outcome.state, outcome.completionToken, outcome.detail, outcome.outcome];
                """,
                under: context
            )

            #expect(
                try RunOutput.decoded([String?].self, from: output) == [
                    "complete", run.completionToken, "scripted-terminal-detail", "succeeded",
                ]
            )
        }
    }

    @Test("cancel() reports an unknown token as a safe no-op, never a throw")
    func cancelWithAnUnknownTokenIsASafeNoOp() async throws {
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            let context = stub.context

            let output = try await runSnippet(
                """
                const outcome = await cancel("no-such-token");
                return [outcome.result, outcome.completionToken];
                """,
                under: context
            )

            #expect(try RunOutput.decoded([String].self, from: output) == ["unknown", "no-such-token"])
        }
    }

    @Test("status() and cancel() refuse a token that is not ASCII", arguments: ["status", "cancel"])
    func aTokenThatIsNotASCIIIsRefused(_ global: String) async throws {
        try await withStubRun(workingDirectory: nil) { stub in
            // The Kelvin sign, which Swift calls equal to the `K` of a ULID.
            let output = try await runSnippet(
                """
                try { await \(global)("01\u{212A}"); return "ran"; } catch (error) { return String(error); }
                """,
                under: stub.context
            )

            #expect(output.contains("\(global)(completionToken)"), "output: \(output)")
        }
    }

    // MARK: - notify() / progress()

    @Test("notify() and progress() reach the session's sink on the run's own correlation")
    func noticesReachTheSinkOnTheRunsCorrelation() async throws {
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            let context = stub.context

            let output = try await runSnippet(
                """
                notify("starting the sweep");
                progress("half way");
                return "done";
                """,
                under: context
            )

            #expect(try RunOutput.decoded(String.self, from: output) == "done")
            // Router writes the second progress event in a merged row that only
            // `close()` writes, so the read settles the session first.
            let events = await settledOperationEvents(of: stub)
            #expect(events.filter { $0.kind == .progress }.map(\.detail) == ["starting the sweep", "half way"])
            #expect(events.allSatisfy { $0.correlationID == context.completionToken })
        }
    }

    @Test("a long snippet loop's notices reach the sink in the order the snippet enqueued them")
    func noticesArriveInSnippetOrder() async throws {
        // No folder: the snippets of these tests have no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            let context = stub.context

            _ = try await runSnippet(
                """
                for (let step = 1; step <= 4; step += 1) {
                    progress("step " + step);
                }
                notify("finished");
                return null;
                """,
                under: context
            )

            #expect(
                await settledOperationEvents(of: stub, ofKind: .progress).map(\.detail) == ["step 1", "step 2", "step 3", "step 4", "finished"]
            )
        }
    }

    // MARK: - No ambient context: there is no session, which is not a fault

    @Test("each run global rejects with a named, repairable error when the run has no session context")
    func runGlobalsRejectWithoutASessionContext() async throws {
        let output = try await runSnippet(
            """
            const calls = [
                ["status", () => status()],
                ["cancel", () => cancel("no-such-token")],
            ];
            const results = [];
            for (const [name, call] of calls) {
                try {
                    await call();
                    results.push(name + ": no-throw");
                } catch (error) {
                    results.push(String(error.message));
                }
            }
            return results;
            """
        )

        let messages = try RunOutput.decoded([String].self, from: output)
        let promiseGlobalNames = ["status", "cancel"]
        #expect(messages.count == promiseGlobalNames.count)
        for (name, message) in zip(promiseGlobalNames, messages) {
            #expect(message.hasPrefix("\(name): "))
            #expect(message.contains(SandboxGlobalError.noSession.description))
        }
    }

    @Test("notify() and progress() are silent no-ops when the run has no session context")
    func noticesAreSilentNoOpsWithoutASessionContext() async throws {
        let output = try await runSnippet(
            """
            notify("nobody is listening");
            progress("still nobody");
            return "done";
            """
        )

        #expect(try RunOutput.decoded(String.self, from: output) == "done")
    }
}

// MARK: - Suite helpers

/// Runs one snippet through a `runCode` tool over an empty registry, under
/// `context` when one is given.
///
/// An empty registry keeps every assertion about the globals themselves: the
/// registry does not change which globals are installed, so no wrapped tool
/// has to exist for them to be reachable. Passing `nil` for `context` is the no-ambient-context mode
/// every other unit suite in this package runs in — a `MultiTool` constructed
/// and called directly, outside any session.
///
/// - Parameters:
///   - code: the snippet to run.
///   - context: the ambient session context to bind around the call, or `nil`
///     to run with no session at all.
/// - Returns: the rendered `runCode` result.
/// - Throws: whatever `MultiTool.call(arguments:)` itself throws.
private func runSnippet(_ code: String, under context: ToolContext? = nil) async throws -> String {
    let multiTool = MultiTool(registry: MultiTool.Registry(surface: APISurface(entries: []), tools: [:]))
    let arguments = RunCodeArguments(code: code)
    guard let context else {
        return try await multiTool.call(arguments: arguments)
    }
    return try await ToolContext.$current.withValue(context) {
        try await multiTool.call(arguments: arguments)
    }
}

/// Renders `names` as a JavaScript array literal of string literals, so a
/// snippet can iterate exactly the set Swift pinned.
///
/// - Parameter names: the identifiers to render.
/// - Returns: the JavaScript array literal.
private func jsArrayLiteral(of names: [String]) -> String {
    "[\(names.map { "\"\($0)\"" }.joined(separator: ", "))]"
}

/// The return type the globals page declares for the function named `name`.
///
/// Read out of the rendered page rather than off the constant that built it,
/// so an assertion about which calls a snippet awaits is checked against the
/// text a model actually reads.
///
/// - Parameters:
///   - name: the global's name.
///   - page: the rendered globals page.
/// - Returns: the declared return type, or `nil` when the page declares no
///   such function.
private func declaredReturnType(of name: String, in page: String) -> String? {
    DeclaredFunction.all(in: page).first { $0.name == name }?.returnType
}

/// One function that a globals page or a `docs(name)` block declares.
private struct DeclaredFunction: Equatable {
    /// The name a snippet calls the function by: `name` for a
    /// `declare function name(...)` line, and `space.name` for a
    /// `function name(...)` line in a `declare namespace space { ... }` block.
    let name: String

    /// The declared return type, for example `Promise<NoResult>` or `void`.
    let returnType: String

    /// The text that opens a top-level declaration.
    private static let topLevelPrefix = "declare function "

    /// The text that opens a declaration in a namespace block.
    private static let memberPrefix = "function "

    /// The text between the parameter list and the return type.
    private static let returnSeparator = "): "

    /// Each function that `text` declares, in text order.
    ///
    /// - Parameter text: a globals page or one `docs(name)` block.
    /// - Returns: the declared functions.
    static func all(in text: String) -> [DeclaredFunction] {
        var namespace: String?
        var functions: [DeclaredFunction] = []
        for line in text.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if let opened = line.wholeMatch(of: /declare namespace ([A-Za-z_$][A-Za-z0-9_$]*) \{/) {
                namespace = String(opened.1)
            } else if line == "}" {
                namespace = nil
            } else if let function = parse(line, in: namespace) {
                functions.append(function)
            }
        }
        return functions
    }

    /// Reads one declaration line.
    ///
    /// - Parameters:
    ///   - line: one trimmed line of the text.
    ///   - namespace: the namespace block that holds the line, or `nil`.
    /// - Returns: the declared function, or `nil` when the line declares none.
    private static func parse(_ line: String, in namespace: String?) -> DeclaredFunction? {
        let prefix = namespace == nil ? topLevelPrefix : memberPrefix
        guard
            line.hasPrefix(prefix),
            let open = line.firstIndex(of: "("),
            let returns = line.range(of: returnSeparator, options: .backwards)
        else {
            return nil
        }
        let name = String(line[line.index(line.startIndex, offsetBy: prefix.count)..<open])
        return DeclaredFunction(
            name: namespace.map { "\($0).\(name)" } ?? name,
            returnType: String(line[returns.upperBound...].dropLast()))
    }
}

/// The name of each global that the globals page declares, in
/// page order — the names this suite iterates. They are read from the page,
/// and no list in this suite names them.
///
/// - Returns: the declared names.
private func documentedGlobalNames() -> [String] {
    declaredFunctionNames(in: MultiTool.sandboxGlobalsPage())
}

/// Renders `text` as a JavaScript string literal.
///
/// A JSON string is a JavaScript string literal, thus the JSON encoder gives
/// the escapes.
///
/// - Parameter text: the text to render.
/// - Returns: the literal.
/// - Throws: when the encoder fails.
private func jsStringLiteral(_ text: String) throws -> String {
    String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
}

/// Runs the enumeration snippet of
/// ``SandboxGlobalsTests/installedGlobalsMatchTheDocumentedGlobals(presence:)``
/// under `context`.
///
/// The snippet returns only names and flags, never the page itself: the page
/// fills most of the return cap of `runCode` by itself.
///
/// - Parameters:
///   - page: the globals page that `docs("globals")` must give.
///   - context: the session context of the run.
/// - Returns: what the snippet found.
/// - Throws: when the run fails, or when its output does not decode.
private func installedGlobalsProbe(expecting page: String, under context: ToolContext) async throws -> InstalledGlobalsProbe {
    let skipped = try JSContextBaseline.globalNames().sorted()
        + [MultiTool.helpGlobalName, MultiTool.docsGlobalName, MultiTool.removedWaitGlobalName]
    let output = try await runSnippet(
        """
        const skipped = new Set(\(jsArrayLiteral(of: skipped)));
        const plainMembers = new Set(Object.getOwnPropertyNames(function () {}));
        const installed = [];
        for (const name of Object.getOwnPropertyNames(globalThis)) {
            if (skipped.has(name) || typeof globalThis[name] !== "function") {
                continue;
            }
            installed.push(name);
            for (const member of Object.getOwnPropertyNames(globalThis[name])) {
                if (!plainMembers.has(member) && typeof globalThis[name][member] === "function") {
                    installed.push(name + "." + member);
                }
            }
        }
        return {
            installed,
            misnamedBlocks: installed.filter(name => !docs(name).startsWith("// " + name + "\\n")),
            pageIsServed: docs("\(MultiTool.sandboxGlobalsDocsTopic)") === \(try jsStringLiteral(page)),
        };
        """,
        under: context
    )
    return try RunOutput.decoded(InstalledGlobalsProbe.self, from: output)
}

/// What the enumeration snippet of ``installedGlobalsProbe(expecting:under:)``
/// returns.
private struct InstalledGlobalsProbe: Decodable {
    /// The name of each installed global, and `name.member` for each own
    /// function member of one.
    let installed: [String]

    /// The names in ``installed`` whose `docs(name)` block does not start
    /// with the line `// <name>`.
    let misnamedBlocks: [String]

    /// Tells if `docs("globals")` gave the expected page.
    let pageIsServed: Bool
}

/// Makes a session context whose run plane has the user presence
/// `userPresence`.
///
/// The context has a run plane of its own and a sink that records, and no
/// Router session: the user presence is the only fact that these tests read.
///
/// - Parameter userPresence: tells if a user can answer questions.
/// - Returns: the context.
private func makeContext(userPresence: UserPresence) -> ToolContext {
    makeContext(on: RunPlane(userPresence: userPresence))
}

/// Makes a session context over `runPlane`, with a sink that records and no
/// Router session.
///
/// - Parameter runPlane: the run plane of the session; the test keeps it, to
///   act on it as a host does.
/// - Returns: the context.
private func makeContext(on runPlane: RunPlane) -> ToolContext {
    ToolContext(
        sessionID: ULID(),
        runPlane: runPlane,
        sink: RecordingEventSink(),
        tool: "runCode",
        op: "runCode",
        completionToken: ToolContext.makeCompletionToken(),
        isCancelled: { false },
        inlineSettleGrace: FormerDefaults.inlineSettleGrace,
        correctiveRetryCap: nil,
        personNoticeSink: DroppingPersonNoticeSink(),
        // No folder: these tests read only the user presence, and no tool reads a folder.
        workingDirectory: nil
    )
}

/// The name of each function that a globals page or a `docs(name)` block
/// declares, in text order. A member of a namespace is named `space.member`.
///
/// - Parameter text: the rendered page or block.
/// - Returns: the declared function names.
private func declaredFunctionNames(in text: String) -> [String] {
    DeclaredFunction.all(in: text).map(\.name)
}

/// The names of the globals that the preface of the page tells a snippet to
/// await, in page order.
///
/// - Parameter page: the rendered globals page.
/// - Returns: each `name` of a `` `name()` `` between the await sentence and
///   the sentence on `notify()`; empty when the page has no such sentence.
private func awaitedNames(in page: String) -> [String] {
    guard
        let start = page.range(of: "Await the ones that return a promise:"),
        let end = page.range(of: "`notify()` and", range: start.upperBound..<page.endIndex)
    else {
        return []
    }
    return page[start.upperBound..<end.lowerBound].matches(of: /`([\w.]+)\(\)`/).map { String($0.1) }
}

/// The field names the globals page's `declare type` line for `name` lists,
/// sorted.
///
/// - Parameters:
///   - name: the declared type's name.
///   - page: the rendered globals page.
/// - Returns: the declared field names in sorted order, or `nil` when the page
///   declares no such type.
private func declaredFields(of name: String, in page: String) -> [String]? {
    let opening = "declare type \(name)"
    guard
        let line = page.split(separator: "\n").first(where: { line in
            line.hasPrefix(opening) && line.dropFirst(opening.count).wholeMatch(of: #/ = \{.*/#) != nil
        }),
        let open = line.firstIndex(of: "{"),
        let close = line.lastIndex(of: "}")
    else {
        return nil
    }
    return line[line.index(after: open)..<close]
        .split(separator: ";")
        .compactMap { $0.split(separator: ":").first?.trimmingCharacters(in: .whitespaces) }
        .sorted()
}
