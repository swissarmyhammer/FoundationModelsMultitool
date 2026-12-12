import Foundation
import ScenarioGrading
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// The label that the result lines and the skip line of the scenario carry.
private let webResearchScenarioName = "webResearch"

/// The request that the model gets, word for word from `web.md`.
private let webResearchPrompt =
    "Find the address of the home page of the Swift programming language on the web. Answer with the URL only."

/// The host that the answer must name: the home page of the Swift
/// programming language.
private let swiftHomePageHost = "swift.org"

/// The snippet call path of the search verb of the web capability.
///
/// `NativeTranscript.typedToolPaths(in:)` gives each path without the
/// `tools.` prefix, thus this is `tools.web.search` as a snippet writes it.
private let webSearchPath = "web.search"

/// The label of the check that a `runCode` snippet of the answer called
/// `tools.web.search`.
private let searchedTheWebCheckName = "searchedTheWeb"

/// How many characters of the reply the `RESULT` line shows.
private let webResearchReplyPreviewCharacters = 120

/// The gated scenario that proves that a real model uses the web
/// capability: `web.md` § "Testing", Level 3.
///
/// **The mount.** `MultiTool.Builder(mode: .open).withWeb(configuration: .keyless)`,
/// vended through `MultiTool.Registry.makeSessionTools(selection:embedder:sample:)` and
/// mounted on the `RoutedSession` that the resolved `.standard` slot vends.
/// This is the wiring that a Router host makes. `.keyless` reads no
/// environment, thus this scenario needs no API key, and it always runs, as
/// the environment rule of `IntegrationTests/Package.swift` asks. The web
/// requests go to the public keyless providers. The outer timeout of
/// `runCode` bounds each snippet.
///
/// **The grade.** Two checks, from `web.md`:
///
/// 1. A `runCode` snippet of the answer called `tools.web.search`. The record
///    is `StreamedAnswer.calls`, the record that `streamAnswer` keeps of each
///    session tool call. `ScenarioCallLog` is not the record here, because
///    it holds the calls of fixture tools only, and `tools.web.search` is a
///    product verb. `OperationToolLiveTests` reads its route from the same
///    record for the same reason.
/// 2. The answer contains `swift.org`.
///
/// **Why the Router path, and not a bare session.** `FilesBareSessionTests`
/// mounts plain tools on a bare `LanguageModelSession`. That path has no
/// record of the snippet calls and does not queue behind
/// `liveProfileTurnstile`. This scenario needs both, thus it resolves a live
/// fixture through `withLiveRouterFixture`, which takes the turnstile.
///
/// Packaged like each gated suite: in the nested `IntegrationTests` package,
/// out of reach of the root `swift test`, run under
/// `swift test --package-path IntegrationTests --no-parallel`, and skipped
/// with a note when the live Router path throws
/// `GenerationError.notWiredForLiveInference`.
@Suite(
    "Gated web research: a real model searches the web and names the Swift home page",
    .serialized
)
struct WebResearchScenarioTests {

    @Test("the model calls tools.web.search from a snippet and answers with swift.org")
    func searchesTheWebAndNamesTheSwiftHomePage() async throws {
        let registry = try MultiTool.Builder(mode: .open)
            .withWeb(configuration: .keyless)
            .buildRegistry()
        try await runGatedAnswerScenario(
            named: webResearchScenarioName,
            prompt: webResearchPrompt,
            // No folder: the web tools have no root folder.
            workingDirectory: nil,
            tools: { try makeSessionTools(of: registry, on: $0) },
            reading: { answer, elapsed in
                GatedAnswerReading(
                    checks: Self.webResearchChecks(answer: answer),
                    resultLine: gatedResultLine(
                        of: answer,
                        elapsed: elapsed,
                        readings: [
                            typedPathsReading(of: answer), primingReading(of: answer), failedCallsReading(of: answer),
                        ],
                        replyPreviewCharacters: webResearchReplyPreviewCharacters))
            })
    }

    /// The conditions that the web research run is graded on, in reporting
    /// order: the route, then the answer.
    ///
    /// - Parameter answer: the streamed answer, with each session tool call it
    ///   made.
    /// - Returns: each condition, for `grade(scenario:checks:)`.
    private static func webResearchChecks(answer: StreamedAnswer) -> [ScenarioCheck] {
        [calledTheVerbsCheck(named: searchedTheWebCheckName, verbPaths: [webSearchPath], in: answer)]
            + answerChecks(answer.answer, containsOneOf: [swiftHomePageHost], mustNotContain: [])
    }
}
