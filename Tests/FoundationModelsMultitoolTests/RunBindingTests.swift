import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsRouter
import Testing
import ULID

@testable import FoundationModelsMultitool

/// Phase-1 coverage for `RunBinding` — eventplan.md § "Async JavaScript"
/// ("Session affinity across the seam"), § "Background tools and the completion
/// token" (the code-mode mount: the background off), and § "The constraint
/// boundary, and the escape hatch" (inner calls never go to the background).
///
/// The JS thread is not a Swift task: a JSC callback lands outside every task
/// tree, so nothing on the `tools.*` route may rely on task-local
/// inheritance. Every test here drives a real `runCode` snippet (or the
/// binding's own mount) under an ambient `ToolContext` a session controls, and
/// asserts what the inner calls actually saw.
@Suite("RunBinding", .ownsTemporaryDirectories)
struct RunBindingTests {
    // MARK: - The code-mode mount: run to completion

    @Test("the inner-call mount runs to completion, so a snippet never receives a handle in place of a value")
    func theInnerCallMountRunsToCompletion() {
        #expect(RunBinding.innerCallMount.mode == .runToCompletion)
    }

    /// The outer `runCode` clock is the one clock of a snippet. An inner call
    /// has no clock of its own.
    @Test("the inner-call mount has no clock, so only the outer runCode clock bounds an inner call")
    func theInnerCallMountHasNoClock() {
        #expect(RunBinding.innerCallMount.timeout == nil)
    }

    /// The slow tool holds its call until the test releases it, and the test
    /// releases it only after the call started. Thus a mount that handed back
    /// a handle at once answers before the real value can arrive. The test
    /// reads no real time.
    @Test("a slow inner call still returns its real value, and never goes to the background")
    func slowInnerCallReturnsItsRealValueWithoutBackgrounding() async throws {
        let slowTool = WindowRecordingTool(name: "slow")
        // No folder: the tools of this test have no root folder.
        try await withOuterRunContext(workingDirectory: nil) { context in
            let binding = RunBinding(context: context)

            let output = try await slowTool.hold.releaseOnArrival {
                try await binding.invoke(slowTool, arguments: NoArguments(unused: nil))
            }

            #expect(output == "slow-result")
            #expect(!PendingRunEnvelope.isRendered(text: output))
            #expect(await context.backgroundRuns().isEmpty)
        }
    }

    // MARK: - Parallel inner calls correlate independently

    @Test("two parallel inner calls under Promise.all carry distinct completion tokens and post to the same session")
    func parallelInnerCallsCorrelateIndependently() async throws {
        let alpha = AmbientRecordingTool(name: "alpha")
        let beta = AmbientRecordingTool(name: "beta")
        let registry = try MultiTool.Builder(mode: .open)
            .addTool(alpha)
            .addTool(beta)
            .buildRegistry()
        let multiTool = MultiTool(registry: registry)
        // No folder: the tools of this test have no root folder.
        try await withStubRun(workingDirectory: nil) { run in
            let context = run.context

            let output = try await ToolContext.$current.withValue(context) {
                try await multiTool.call(
                    arguments: RunCodeArguments(code: "return await Promise.all([tools.alpha(), tools.beta()]);")
                )
            }

            #expect(output == "[\"alpha-result\",\"beta-result\"]")
            let observations = alpha.observations + beta.observations
            #expect(observations.count == 2)
            #expect(Set(observations.compactMap(\.completionToken)).count == 2)
            #expect(observations.allSatisfy { $0.completionToken != context.completionToken })
            #expect(observations.allSatisfy { $0.sessionID == context.sessionID })
            // Each inner call posts its own progress detail. The terminal event of
            // each inner call also reaches the session as a progress event, with
            // the output of that call as its detail.
            #expect(
                Set(await settledOperationEvents(of: run, ofKind: .progress).map(\.detail))
                    == ["alpha ran", "beta ran", "alpha-result", "beta-result"])
        }
    }

    // MARK: - Binding capture, not inheritance

    @Test("two MultiTool instances over one registry never cross-route their runs' events")
    func concurrentInstancesOverOneRegistryNeverCrossRoute() async throws {
        let shared = AmbientRecordingTool(name: "shared")
        let registry = try MultiTool.Builder(mode: .open).addTool(shared).buildRegistry()
        // No folder: the tools of this test have no root folder.
        try await withStubRun(workingDirectory: nil) { firstRun in
            // No folder: the tools of this test have no root folder.
            try await withStubRun(workingDirectory: nil) { secondRun in
                let firstContext = firstRun.context
                let secondContext = secondRun.context
                let code = "return await tools.shared();"
                let first = MultiTool(registry: registry)
                let second = MultiTool(registry: registry)

                async let firstOutput = ToolContext.$current.withValue(firstContext) {
                    try await first.call(arguments: RunCodeArguments(code: code))
                }
                async let secondOutput = ToolContext.$current.withValue(secondContext) {
                    try await second.call(arguments: RunCodeArguments(code: code))
                }
                _ = try await (firstOutput, secondOutput)

                for (run, context) in [(firstRun, firstContext), (secondRun, secondContext)] {
                    let events = await recordedOperationEvents(of: run)
                    #expect(!events.isEmpty)
                    #expect(events.allSatisfy { $0.correlationID == context.completionToken })
                }
                #expect(
                    Set(shared.observations.compactMap(\.sessionID)) == [firstContext.sessionID, secondContext.sessionID]
                )
            }
        }
    }

    // MARK: - The source of a question of an inner call

    /// A wrapped tool that asks a question with no source gets its own name
    /// as the source, and not the name of the `runCode` tool whose snippet
    /// made the call.
    @Test("a question of a wrapped tool through runCode carries the inner tool as its source")
    func aWrappedToolQuestionHasTheInnerToolAsItsSource() async throws {
        let registry = try MultiTool.Builder(mode: .open).addTool(QuestionAskingTool()).buildRegistry()
        // No folder: the tool of this test has no root folder.
        try await withStubRun(workingDirectory: nil) { stub in
            try await withScriptedElicitationSink(run: stub, answering: .decline) { sink in
                _ = try await runSnippet(
                    "return await tools.\(QuestionAskingTool.toolName)();", over: registry, under: stub.context)
                let request = try #require(await sink.observedRequest)

                #expect(request.typedSource == .tool(QuestionAskingTool.toolName))
            }
        }
    }

    // MARK: - Explicit re-bind across the JS seam

    @Test("a tools.* call re-binds the ambient context explicitly, and work that inherits no task-locals inside it sees none")
    func innerCallRebindsTheAmbientContextExplicitly() async throws {
        let recorder = AmbientRecordingTool(name: "recorder")
        let registry = try MultiTool.Builder(mode: .open).addTool(recorder).buildRegistry()
        let multiTool = MultiTool(registry: registry)
        // No folder: the tools of this test have no root folder.
        try await withOuterRunContext(workingDirectory: nil) { context in
            _ = try await ToolContext.$current.withValue(context) {
                try await multiTool.call(arguments: RunCodeArguments(code: "return await tools.recorder();"))
            }

            let observation = try #require(recorder.observations.first)
            #expect(observation.completionToken != nil)
            #expect(observation.completionToken != context.completionToken)
            #expect(observation.sessionID == context.sessionID)
            #expect(observation.uninheritedContextWasNil)
        }
    }
}

/// A tool that asks the user one question with no source, through the context
/// of its call, and returns the action of the answer.
private struct QuestionAskingTool: Tool {
    /// The name of the tool.
    static let toolName = "askingTool"

    let name = toolName
    let description = "Asks the user one question."

    func call(arguments: NoArguments) async throws -> String {
        let context = try #require(ToolContext.current)
        let request = ElicitationRequest(
            message: "Proceed?", elicitationId: ULID(), requestedSchema: ElicitationRequestedSchema(properties: [:]))
        return try await context.elicit(request).action.rawValue
    }
}
