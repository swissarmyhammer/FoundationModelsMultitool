import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsRouter
import ScenarioGrading
import Testing
import os

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// M4a coverage for `MultiTool`: the `runCode` `Tool` conformance that wires
/// together every prior milestone — `JSCInterpreter` (M1), `ArgumentMarshaler`
/// + `ToolInvoker` (M3), `MultiTool.Builder` + `APISurface` (M2.5), and
/// `ResultRenderer` (M5) — into a single working execution path: `tools.*`
/// installed in a fresh sandbox per call, dispatching into real wrapped
/// `Tool`s. No model is needed for any of this; `RunCodeArguments` is built
/// directly, standing in for what a real agent loop (M4b) would decode.
@Suite("MultiToolExecution", .ownsTemporaryDirectories)
struct MultiToolExecutionTests {
    // MARK: - The runCode envelope (eventplan.md § "The constraint boundary")

    @Test("runCode's schema exposes code alone — waiting is not one of its options")
    func runCodeSchemaExposesCodeAlone() throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(TempTool()).buildRegistry()

        let schema = try ToolAPIRenderer.jsonSchemaString(for: MultiTool(registry: registry).parameters)

        #expect(schema.contains("code"))
        // `runCode` always backgrounds, so the concept of waiting is out of the
        // schema rather than set to zero (task ^cv98vff). A model cannot ask
        // for a shape this tool does not have.
        #expect(!schema.contains("waitSeconds"))
        #expect(!schema.contains("timeout"))
    }

    /// A snippet can run for hours, so the tool states the background mount
    /// itself rather than take whatever mount its composition site applies.
    /// The per-call work bound stays with the tool as well, thus no site can
    /// raise it over the configured ceiling.
    @Test("runCode declares the background mount, and bounds each call at the configured ceiling")
    func runCodeDeclaresTheBackgroundMount() throws {
        let ceiling: TimeInterval = 30
        let registry = try MultiTool.Builder(mode: .open).addTool(TempTool()).buildRegistry()
        let multiTool = MultiTool(
            registry: registry, configuration: MultiToolConfiguration(executionTimeLimit: ceiling))

        #expect(multiTool.mount == ToolMount(mode: .background, timeout: nil))
        let bound = multiTool.timeout(from: RunCodeArguments(code: "return 1;").generatedContent)
        #expect(bound == ceiling)
    }

    /// A host that sets no `executionTimeLimit` gives `runCode` no clock: a
    /// top-level call states no tool-level timeout, and the caller cancels.
    @Test("a top-level runCode under the default configuration states no tool-level timeout")
    func defaultTopLevelRunCodeStatesNoTimeout() throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(TempTool()).buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let bound = multiTool.timeout(from: RunCodeArguments(code: "return 1;").generatedContent)

        #expect(bound == nil)
    }

    /// A nested `tools.runCode` runs inside the outer `runCode` call. The
    /// clock of the outer call bounds it, thus the nested run states no clock
    /// of its own.
    @Test("a nested runCode states no tool-level timeout, so the outer runCode clock is its one clock")
    func nestedRunCodeStatesNoTimeout() throws {
        let ceiling: TimeInterval = 30
        let registry = try MultiTool.Builder(mode: .open).addTool(TempTool()).buildRegistry()
        let nested = MultiTool(
            registry: registry, configuration: MultiToolConfiguration(executionTimeLimit: ceiling), depth: 1)

        let bound = nested.timeout(from: RunCodeArguments(code: "return 1;").generatedContent)

        #expect(bound == nil)
    }

    @Test("runCode arguments carrying only code still decode")
    func runCodeArgumentsDecodeFromCodeAlone() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(TempTool()).buildRegistry()
        let content = try ArgumentMarshaler.marshalArguments(.object(["code": .string("return 1 + 1;")]))

        let arguments = try RunCodeArguments(content)

        #expect(arguments.code == "return 1 + 1;")
        #expect(try await MultiTool(registry: registry).call(arguments: arguments) == "2")
    }

    // MARK: - Composition: intermediates stay in the sandbox

    @Test("composing two tools in one snippet returns only the final value; intermediates never appear in the rendered output")
    func composedSnippetReturnsOnlyFinalValue() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(CitiesTool())
            .addTool(TempTool())
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: """
                const cities = (await tools.getCities()).cities;
                const temps = [];
                for (const c of cities) {
                  temps.push((await tools.getTemperature({ city: c })).tempC);
                }
                return Math.max(...temps);
                """)
        )

        #expect(output == "33")
        for intermediate in ["AAA", "BBB", "CCC", "11", "22"] {
            #expect(!output.contains(intermediate))
        }
    }

    // MARK: - Grouped-namespace dispatch

    @Test("tools.github.<name> dispatches to the correct grouped tool")
    func groupedCallDispatchesToCorrectTool() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addGroup(named: "github", [IssueCountTool()])
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: "return (await tools.github.getIssueCount({ repo: 'demo' })).count;")
        )

        #expect(output == "42")
    }

    // MARK: - The async promise-pump bridge (eventplan.md "Async JavaScript")

    @Test("an async (delayed) tool's result arrives through the promise-pump bridge, off the main thread, when the snippet's unawaited return settles at the boundary")
    func delayedToolResolvesThroughTheAsyncBridge() async throws {
        let delayedTool = DelayedTool()
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(delayedTool)
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        // `return tools.delayed();`, with no `await`, is correct per
        // eventplan.md: "An unawaited return settles at the boundary...
        // `return tools.x.y(...)` is correct." The call is pending until the
        // test releases it, after the call came, or when the run ended first.
        let output = try await delayedTool.hold.releaseOnArrival {
            try await multiTool.call(arguments: RunCodeArguments(code: "return tools.delayed();"))
        }

        #expect(output == "\"delayed-result\"")
        #expect(delayedTool.ranOnMainThread == false)
    }

    @Test("an explicitly awaited tools.* call resolves to the tool's real result")
    func awaitedDelayedToolCallResolvesToItsValue() async throws {
        let delayedTool = DelayedTool()
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(delayedTool)
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await delayedTool.hold.releaseOnArrival {
            try await multiTool.call(
                arguments: RunCodeArguments(code: "const result = await tools.delayed(); return result;")
            )
        }

        #expect(output == "\"delayed-result\"")
        #expect(delayedTool.ranOnMainThread == false)
    }

    /// Each call waits at one ``Rendezvous`` until the other call has
    /// arrived. A bridge that ran the calls one after another leaves the first
    /// call waiting for a call that cannot start, and the test hangs. Calls
    /// that ran concurrently always meet, thus the test reads no real time
    /// (card `^kdtrmhv`: no test checks the speed of the machine).
    @Test("Promise.all over two tools.* calls runs both at the same time")
    func promiseAllRunsToolCallsConcurrently() async throws {
        let rendezvous = Rendezvous(partySize: Self.concurrentCallCount)
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(RendezvousTool(rendezvous: rendezvous))
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: """
                await Promise.all([tools.\(RendezvousTool.toolName)(), tools.\(RendezvousTool.toolName)()]);
                return "done";
                """)
        )
        // This snippet fires both calls and answers with a status word, so it
        // carries nothing either call returned and the run closes with
        // `ToolReturnLedger`'s notice. That is the notice reporting correctly
        // rather than noise — the whole output is asserted, not a loosened
        // comparison, so a reword of the notice reaches this test too.
        #expect(output == "\"done\"\n\n\(ToolReturnLedger.uncarriedReturnNotice)")
    }

    /// How many `tools.*` calls the `Promise.all` snippet starts together.
    private static let concurrentCallCount = 2

    /// The floating call waits on a gate that the interpreter opens when the
    /// snippet code ended (see ``SnippetEndSignalingInterpreter``). Thus the
    /// call always ends after the snippet code ended, in a fixed order, and
    /// the test reads no real time.
    @Test("a floating (unawaited) tools.* call still completes its real work before runCode returns")
    func floatingToolCallSettlesBeforeReturn() async throws {
        let snippetEnded = TestGate()
        let delayedTool = DelayedTool(hold: HeldCall(release: snippetEnded))
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(delayedTool)
            .buildRegistry()
        let multiTool = MultiTool(registry: registry, interpreter: SnippetEndSignalingInterpreter(opening: snippetEnded))

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: "tools.delayed(); return \"done\";")
        )

        // The floating call ends after the snippet code ended, so the run
        // waited for it, and `PendingInnerCalls` names it (task `^6nnykct`).
        // `ToolReturnLedger` does not record its value, because the snippet
        // could not carry it. The whole output is asserted.
        let unawaitedNotice = [
            PendingInnerCalls.noticeLead,
            "- tools.delayed: tool \"delayed\", op \"delayed\"",
            PendingInnerCalls.noticeAction,
        ].joined(separator: "\n")
        #expect(output == "\"done\"\n\n\(unawaitedNotice)")
        #expect(delayedTool.ranOnMainThread != nil)
    }

    @Test("a validation failure inside an awaited tools.* call rejects with the identical ToolInvokerError message text the v1 blocking bridge produced")
    func awaitedValidationFailureRejectsWithIdenticalMessageText() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(TempTool()).buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(
            arguments: RunCodeArguments(code: """
                try {
                  await tools.getTemperature({});
                  return "unreachable";
                } catch (e) {
                  return e.message;
                }
                """)
        )
        let message = try JSONDecoder().decode(String.self, from: Data(output.utf8))

        #expect(message.hasSuffix("Tool \"getTemperature\" is missing its required argument \"city\"."))
    }

    // MARK: - Mis-called tool: repairable error, not a crash

    @Test("a mis-called tool (missing required argument) surfaces ResultRenderer's repairable error text, not a crash")
    func misCalledToolSurfacesRepairableErrorText() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(TempTool())
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)

        let output = try await multiTool.call(arguments: RunCodeArguments(code: "return tools.getTemperature({});"))

        #expect(output.contains(RepairDirective.repairSnippet.closingLine))
        #expect(output.contains("city"))
    }

    // MARK: - Description: the no-system-prompt error-recovery contract

    @Test("runCode's description alone carries the searchTools-first workflow and the error-recovery contract — no system prompt required")
    func descriptionCarriesTheErrorRecoveryContract() throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(TempTool()).buildRegistry()
        // Collapse the multiline literal's hard line-wraps to single spaces
        // so an assertion probes the guidance, not incidental wrapping.
        let description = MultiTool(registry: registry)
            .description
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")

        // runCode is a general-purpose isolated runtime. `sessionInstructions`
        // no longer exists (task tkrdwb8), so the contract lives entirely in the
        // two mounted descriptions, and task 5qadve5 split it between them: the
        // mandate to search first is asserted once, on searchTools' own
        // description, which is in the prompt alongside this one. runCode's
        // share is the sentence pointing the snippet at what searchTools returned.
        #expect(description.contains("isolated JavaScript runtime"))
        #expect(description.contains("arithmetic, string work, dates, sorting"))
        #expect(!description.localizedCaseInsensitiveContains("real-time"))
        // The dialect and its boundary, named. A real-model run opened with `import
        // requests` and Python comments, which the description permitted by
        // saying only what the runtime *is*. The engine is named because a
        // model already knows what JavaScriptCore implies — no module loader,
        // none of node's, deno's or bun's APIs — so naming it carries the whole
        // restriction in one word.
        #expect(description.contains("JavaScriptCore, core JavaScript only"))
        #expect(description.contains("`import` and `require` do not exist"))
        #expect(description.contains("no node, deno or bun APIs"))
        #expect(description.contains("every function you can call is under `tools.*`"))
        // Coordination is awaiting, and `wait()` is forbidden by name. Naming a
        // thing to forbid it normally puts it back in the option set — the
        // reason refusal is never named below — but `wait()` is already in the
        // option set from outside: a model that learned the old sandbox
        // global still writes it, so a prohibition has to name what it
        // overrides. The sandbox keeps the name only for a repair text. A pending
        // envelope and the description carry the same shared pending text
        // (tasks ^4qcf1v9 and ^1dzf1za), so the two texts cannot pull the model
        // two ways. No text sends the model to a `wait` tool: none is mounted.
        #expect(description.contains("Awaiting a call is the whole of how a snippet coordinates its work"))
        #expect(description.contains("do not wait()"))
        #expect(description.contains("never time a call or poll for one"))
        #expect(description.contains(PendingRunEnvelope.pendingWorkInstruction))
        #expect(!description.contains("wait tool"))
        // Persona-free, and refusal is never named — naming it would put it
        // back in the option set. An honest failure report replaces it.
        #expect(!description.localizedCaseInsensitiveContains("helpful assistant"))
        #expect(!description.localizedCaseInsensitiveContains("refus"))
        // No exemption clause survives: task 5qadve5 deleted the arithmetic
        // carve-out, so nothing gives a reason to skip the search.
        #expect(!description.localizedCaseInsensitiveContains("needs no functions"))
        // The snippet runs against the paths searchTools returned, and the
        // trigger is never the model's own confidence.
        #expect(description.contains("the exact `tools.*` paths searchTools returned"))
        #expect(!description.localizedCaseInsensitiveContains("if you are unsure"))
        // Every call is awaited, and only the returned value escapes the sandbox.
        #expect(description.localizedCaseInsensitiveContains("await every call"))
        #expect(description.contains("only that value comes back"))
        // Answer only from real returns — never own knowledge, never invented,
        // and never an outcome no snippet returned. Buried lower down, this was
        // violated by runs reporting a booking confirmed with nothing invoked.
        #expect(description.contains("Answer only from what the snippet returns"))
        #expect(description.localizedCaseInsensitiveContains("never state a fact"))
        #expect(description.localizedCaseInsensitiveContains("never claim success"))
        // The fix-and-retry contract.
        #expect(description.contains("call runCode again"))
        // The ambient-globals pointer (eventplan.md "The sandbox globals"): the
        // globals carry no searchTools entry, so this description is the only
        // place the model learns they exist — and it carries the pointer, not
        // the contract, which `docs("globals")` hands back on demand
        // (`SandboxGlobalsTests` pins what comes back).
        #expect(description.contains("never appear in searchTools"))
        #expect(description.contains("docs(\"\(MultiTool.sandboxGlobalsDocsTopic)\")"))
    }

    // MARK: - directMode(): a surface with discovery taken away

    @Test("registry.directMode() drops the searchTools affordance; neither arm reports a wait tool")
    func directModeReportsRunCodeOnlySurface() throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(CitiesTool())
            .buildRegistry()

        #expect(registry.isDirectMode == false)
        #expect(registry.supportsSearchTools == true)
        // No `wait` in either arm: a settled background run comes back to the
        // session as mail, and `makeSessionTools(selection:)` mounts no `wait`.
        #expect(registry.affordances == ["runCode", "searchTools"])

        let direct = registry.directMode()

        #expect(direct.isDirectMode == true)
        #expect(direct.supportsSearchTools == false)
        #expect(direct.affordances == ["runCode"])
        // `directMode()` only flips the affordance metadata — the executable
        // surface itself (and its rendered catalog) is unchanged.
        #expect(direct.surface.entries.map(\.path) == registry.surface.entries.map(\.path))
    }

    // MARK: - makeSessionTools(): the array a host mounts, in presentation order

    @Test("makeSessionTools() presents searchTools before runCode")
    func sessionToolsPresentDiscoveryBeforeExecution() throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(CitiesTool())
            .buildRegistry()

        let mounted = try registry.makeSessionTools(selection: nil)

        // Discover, then execute. No `wait` tool is mounted: a settled
        // background run comes back to the session as mail.
        #expect(mounted.map(\.name) == ["searchTools", "runCode"])
    }

    @Test("A direct-mode registry vends runCode alone — there is no searchTools to present and no wait tool")
    func directModeSessionToolsOmitSearchTools() throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(CitiesTool())
            .buildRegistry()
            .directMode()

        let mounted = try registry.makeSessionTools(selection: nil)

        // Direct mode drops discovery and nothing else: a slow `runCode` still
        // goes to the background, and its result still comes back as mail.
        #expect(mounted.map(\.name) == ["runCode"])
    }

    /// Mounts the direct-mode tools of a catalog with one flat entry and one
    /// grouped entry, and returns the `runCode` among them.
    ///
    /// - Returns: the mounted `runCode` and the registry it reads.
    /// - Throws: what the build or the mount throws, or a missing `runCode`.
    private func mountDirectModeRunCode() throws -> (runCode: MultiTool, registry: MultiTool.Registry) {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(CitiesTool())
            .addGroup(named: "github", [IssueCountTool()])
            .buildRegistry()
            .directMode()
        let mounted = try registry.makeSessionTools(selection: nil)
        let runCode = try #require(mounted.compactMap { $0 as? MultiTool }.first)
        return (runCode, registry)
    }

    @Test("A direct-mode runCode names no searchTools, in its description or in its argument schema")
    func directModeRunCodeNamesNoSearchTools() throws {
        let runCode = try mountDirectModeRunCode().runCode
        let schema = try ToolAPIRenderer.jsonSchemaString(for: runCode.parameters)

        // Direct mode mounts no searchTools. A text that sends the model to
        // it sends the model to a tool that does not exist.
        #expect(!runCode.description.contains("searchTools"))
        #expect(!schema.contains("searchTools"))
    }

    @Test("A direct-mode runCode description declares the signature of each catalog entry under its full path")
    func directModeRunCodeDeclaresEachCatalogEntry() throws {
        let (runCode, registry) = try mountDirectModeRunCode()

        // The model reads each signature before its first snippet, so no
        // failed snippet is necessary to learn one.
        for entry in registry.surface.entries {
            #expect(runCode.description.contains("// tools.\(entry.path)\n\(entry.descriptor.declaration)"))
        }
        #expect(runCode.description.contains("// tools.github.getIssueCount"))
    }

    @Test("Both vended tools are backed by the registry they were vended from, not an empty one")
    func vendedToolsAreBackedByTheirOwnRegistry() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(CitiesTool())
            .buildRegistry()

        let mounted = try registry.makeSessionTools(selection: nil)

        // The runCode half dispatches into the registry's real wrapped tool:
        // a `MultiTool` over an empty registry would render a repairable
        // error for `tools.getCities` instead of the itinerary.
        // Found by type, never by position: a positional read silently tested
        // the wrong tool the moment the array grew.
        let runCode = try #require(mounted.compactMap { $0 as? MultiTool }.first)
        let itinerary = try await runCode.call(
            arguments: RunCodeArguments(code: #"return (await tools.getCities()).cities.join("-");"#)
        )
        #expect(itinerary == "\"AAA-BBB-CCC\"")

        // The searchTools half searches the same registry's rendered catalog.
        // `selection: nil` leaves the searcher in cheap retrieval, so this
        // needs no model.
        let searchTools = try #require(mounted.first as? SearchToolsTool)
        let discovery = try await searchTools.call(arguments: SearchToolsArguments(task: "the cities on the trip"))
        #expect(discovery.contains("tools.getCities"))
    }

    // MARK: - A settled background run comes back as mail

    /// How long the collector of the removed-`wait()` test waits for its own
    /// snippet, in seconds.
    ///
    /// The collector runs on a session whose run clock is a `ManualRunClock`
    /// that the test never advances. Thus this period never ends, and the
    /// value has no effect on the result (card `^pfvdg5b`: no test checks the
    /// speed of the machine). The collector snippet throws at its first
    /// statement, thus it settles, and the settle is the event that ends the
    /// wait. The gated snippet runs on a mount with no wait at all, thus no
    /// time decides which of the two envelopes is pending.
    private static let collectorGrace: TimeInterval = 1

    /// The seconds argument of the removed sandbox `wait()` in the snippet
    /// that tries to collect a run. The call throws before it reads the
    /// argument, thus the value has no effect.
    private static let removedWaitSecondsArgument = 1

    /// A `runCode` over one ``GatedCodeTool``.
    ///
    /// - Parameters:
    ///   - gate: The gate the tool waits on.
    ///   - inlineSettleGrace: How long a mounted call waits for its snippet.
    /// - Returns: The tool.
    private static func gatedRunCode(gate: ReleaseGate, inlineSettleGrace: TimeInterval) throws -> MultiTool {
        MultiTool(
            registry: try MultiTool.Builder(mode: .open).addTool(GatedCodeTool(gate: gate)).buildRegistry(),
            configuration: MultiToolConfiguration(inlineSettleGrace: inlineSettleGrace)
        )
    }

    /// The prompts after the first one that carry the gated tool's result.
    ///
    /// - Parameter prompts: Every prompt the backend got, in order.
    /// - Returns: The later prompts that contain ``mailProbeResultCode``.
    private static func laterPromptsCarryingTheResult(_ prompts: [String]) -> [String] {
        prompts.dropFirst().filter { $0.contains(mailProbeResultCode) }
    }

    @Test("a background runCode that settles after the answer comes back as one mail submission that carries the result, and exactly one")
    func settledRunComesBackAsOneMail() async throws {
        let gate = ReleaseGate()
        let prompts = MailProbePrompts()
        let pending = OSAllocatedUnfairLock<PendingRunEnvelope?>(initialState: nil)
        let session = try await makeMailProbeSession(
            mounting: try Self.gatedRunCode(gate: gate, inlineSettleGrace: 0),
            prompts: prompts
        ) { index, runCode in
            // The first submission starts the snippet and then does nothing
            // more, as the pending envelope tells the model to do when no
            // other work can be done. Every later submission only answers.
            guard index == 0 else { return "answered" }
            let envelope = try mailProbeEnvelope(
                try await runCode.call(arguments: RunCodeArguments(code: gatedCodeSnippet)))
            pending.withLock { $0 = envelope }
            return "the result comes back later"
        }
        // `ReleaseGate.wait()` does not end on cancellation, and `close()`
        // waits for each run body to end. Thus the gate opens on every path
        // before the session closes. A second release has no effect.
        try await closing(session) {
            try await ensuring({ await gate.release() }) {
                let log = await SessionOutputLog.reading(session)

                let first = try await log.ask("start the snippet")
                let token = try #require(pending.withLock { $0 }).completionToken
                await gate.release()
                let runMail = try await log.deliveredRunMail(settling: token)
                let afterMail = prompts.all
                // One more caller message after the mail: mail that stays in the
                // outbox, or a second copy of it, goes into this submission.
                let followUp = try await log.ask("one more message")
                let all = prompts.all

                // The run mail starts its own answer. That answer delivers the run
                // mail, and no mail other than run mail of the same run (a progress
                // or message mail of the run can wait in the queue and go with it).
                // The follow-up answer delivers only the follow-up.
                let mailOfTheRun = Set(await log.allRunMailIds(of: token))
                #expect(first.answer.mailIds == [first.id])
                #expect(runMail.answer.mailIds.contains(runMail.id))
                #expect(
                    Set(runMail.answer.mailIds).isSubset(of: mailOfTheRun),
                    "the run mail answer delivered: \(runMail.answer.mailIds), run mail: \(mailOfTheRun)")
                #expect(runMail.event.detail.contains(mailProbeResultCode), "run mail: \(runMail.event.detail)")
                #expect(followUp.answer.mailIds == [followUp.id])
                #expect(await log.runMailIds(settling: token) == [runMail.id])
                #expect(await log.deliveredMailIds.filter { $0 == runMail.id }.count == 1)
                #expect(afterMail.count == 2)
                #expect(all.count == 3)
                #expect(Self.laterPromptsCarryingTheResult(all).count == 1)
            }
        }
    }

    /// Records the fix of task `^11cfnx0` for the finding of task `^q4jrnd0`.
    /// A run that the sandbox `wait()` global collected was ALSO delivered as
    /// mail, because `RunPlane.wait` does not withdraw the staged
    /// terminal event. Thus the model read the result two times. The global is
    /// removed. A snippet that calls `wait()` now gets the repair text at once,
    /// with no result in it, and the run comes back one time only, as mail.
    @Test("a snippet that calls the removed sandbox wait() gets the repair text, and the run comes back as exactly one mail")
    func sandboxWaitIsRemovedAndTheRunComesBackAsOneMail() async throws {
        let gate = ReleaseGate()
        let prompts = MailProbePrompts()
        let refused = OSAllocatedUnfairLock<String?>(initialState: nil)
        let token = OSAllocatedUnfairLock<String?>(initialState: nil)
        try await withStubRun(runClock: ManualRunClock()) { collectorRun in
            let collectorMount = try #require(
                collectorRun.context.mount(
                    Self.gatedRunCode(gate: gate, inlineSettleGrace: Self.collectorGrace), as: .synchronous)
                    as? any Tool<RunCodeArguments, String>)
            let session = try await makeMailProbeSession(
                mounting: try Self.gatedRunCode(gate: gate, inlineSettleGrace: 0),
                prompts: prompts
            ) { index, runCode in
                guard index == 0 else { return "answered" }
                // The gated snippet runs on a mount with no wait, so its call
                // answers with a pending envelope at once. A second snippet then
                // tries to collect the run with the removed sandbox `wait()`, on a
                // mount that waits for its snippet to settle, and the gate opens
                // after it.
                let pending = try mailProbeEnvelope(
                    try await runCode.call(arguments: RunCodeArguments(code: gatedCodeSnippet)))
                token.withLock { $0 = pending.completionToken }
                let collector = "return (await wait(\"\(pending.completionToken)\", "
                    + "\(Self.removedWaitSecondsArgument))).detail;"
                let answer = try await collectorMount.call(arguments: RunCodeArguments(code: collector))
                refused.withLock { $0 = answer }
                await gate.release()
                return "the result comes back later"
            }
            // `ReleaseGate.wait()` does not end on cancellation, and `close()`
            // waits for each run body to end. Thus the gate opens on every
            // path before the sessions close. A second release has no effect.
            try await closing(session) {
                try await ensuring({ await gate.release() }) {
                    let log = await SessionOutputLog.reading(session)

                    _ = try await log.ask("start the snippet and try to collect it")
                    let completionToken = try #require(token.withLock { $0 })
                    let runMail = try await log.deliveredRunMail(settling: completionToken)
                    let followUp = try await log.ask("one more message")
                    let all = prompts.all

                    let collector = try #require(refused.withLock { $0 })
                    #expect(!PendingRunEnvelope.isRendered(text: collector))
                    #expect(collector.contains(SandboxGlobalError.waitRemoved.description))
                    #expect(!collector.contains(mailProbeResultCode))
                    #expect(runMail.event.detail.contains(mailProbeResultCode), "run mail: \(runMail.event.detail)")
                    #expect(await log.runMailIds(settling: completionToken) == [runMail.id])
                    #expect(await log.deliveredMailIds.filter { $0 == runMail.id }.count == 1)
                    #expect(followUp.answer.mailIds == [followUp.id])
                    #expect(Self.laterPromptsCarryingTheResult(all).count == 1)
                }
            }
        }
    }

    // MARK: - The detail of a settled background run has a bound

    /// How many times its cap the overlong snippet writes to each section.
    private static let overflowFactor = 10

    /// The caps the overlong snippet runs against: the stock ones.
    private static let overflowConfiguration = MultiToolConfiguration(inlineSettleGrace: 0)

    /// How many sections the detail of the overlong snippet holds: the return
    /// value, and the console output.
    private static let renderedSectionCount = 2

    /// How much of a detail a failure message shows. The whole detail is many
    /// thousand characters, which would hide the reason for the failure.
    private static let failureExcerptLength = 200

    /// A snippet that logs ``overflowFactor`` times the console cap and
    /// returns ``overflowFactor`` times the return value cap. It calls no
    /// tool, thus its detail holds the two capped sections and nothing more.
    private static var overlongSnippet: String {
        let logged = overflowConfiguration.consoleCharacterLimit * overflowFactor
        let returned = overflowConfiguration.returnValueCharacterLimit * overflowFactor
        return "console.log(\"c\".repeat(\(logged))); return \"r\".repeat(\(returned));"
    }

    /// Router commit f3b72f5 removed its tail cut of a run's `detail`, and the
    /// detail comes back to the model as mail. Thus `ResultRenderer` is the
    /// only bound on the detail of a background `runCode`: each section it
    /// cuts keeps at most its named cap.
    @Test("the detail of a background runCode with ten times too much output keeps each section within its named cap")
    func overlongBackgroundRunCodeDetailStaysWithinTheCaps() async throws {
        try await withOuterRunContext { context in
            let runCode = MultiTool(
                registry: try MultiTool.Builder(mode: .open).addTool(TempTool()).buildRegistry(),
                configuration: Self.overflowConfiguration
            )
            let mounted = try #require(
                context.mount(runCode, as: .synchronous) as? any Tool<RunCodeArguments, String>)

            let envelope = try mailProbeEnvelope(
                try await mounted.call(arguments: RunCodeArguments(code: Self.overlongSnippet)))
            let terminal = try await TerminalDetail.settledEvent(
                of: envelope.completionToken, in: context)

            let sections = terminal.detail.components(separatedBy: ResultRenderer.consoleSectionSeparator)
            try #require(
                sections.count == Self.renderedSectionCount,
                "detail began: \(terminal.detail.prefix(Self.failureExcerptLength))")
            let returned = try #require(TerminalDetail.keptText(of: sections[0]))
            let logged = try #require(TerminalDetail.keptText(of: sections[1]))
            #expect(returned.count <= Self.overflowConfiguration.returnValueCharacterLimit)
            #expect(logged.count <= Self.overflowConfiguration.consoleCharacterLimit)
        }
    }
}
