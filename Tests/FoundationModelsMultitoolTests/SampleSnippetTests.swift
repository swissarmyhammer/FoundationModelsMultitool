import FoundationModelsMetadataRegistry
import FoundationModelsRouter
import Testing

@testable import FoundationModelsMultitool

/// Coverage for `SampleSnippet` — the generation-and-repair loop `searchTools`
/// runs to come back with code rather than only signatures.
///
/// Every case drives a `ScriptedLanguageModel`, so the loop is exercised with
/// zero GPU: the fixture decides exactly what the generator "writes", and the
/// assertions are about which failure the gate detected, what it fed back, and
/// when it gave up.
@Suite("SampleSnippet")
struct SampleSnippetTests {
    /// A snippet that passes every gate against the shared catalog below.
    static let goodSnippet = """
        ```js
        const trip = await tools.getCities({});
        const temp = await tools.getTemperature({ city: trip.cities[0] });
        return temp.tempC;
        ```
        """

    /// The catalog the gate checks a candidate against.
    static func entries() throws -> [APISurface.Entry] {
        try MultiTool.Builder(mode: .open)
            .addTool(CitiesTool())
            .addTool(TempTool())
            .build()
            .entries
    }

    /// The count of attempts that these tests give as the host. The host
    /// gives the count, and the library has no default, so it is not 3 here:
    /// a loop that used another count would fail the tests.
    static let attemptLimit = 4

    /// Builds a config over `model`.
    ///
    /// - Parameter model: the scripted model every turn goes to.
    /// - Returns: the config to hand `SampleSnippet.generate`.
    static func config(over model: ScriptedLanguageModel) -> SampleSnippetConfig {
        SampleSnippetConfig(model: model, interpreter: JSCInterpreter(), attemptLimit: attemptLimit)
    }

    /// `reply` once for each attempt the loop makes, so a reply the gate
    /// rejects is answered again on each retry and the script does not run
    /// out.
    ///
    /// - Parameter reply: the canned generator reply.
    /// - Returns: `reply`, ``attemptLimit`` times.
    static func everyAttempt(_ reply: String) -> [String] {
        Array(repeating: reply, count: attemptLimit)
    }

    /// Runs the loop over a model scripted with `replies`.
    ///
    /// - Parameter replies: one canned generator reply per expected turn.
    /// - Returns: the accepted snippet (or `nil`), the outcome of the loop,
    ///   and the calls the model received, in turn order.
    static func generate(
        replies: [String]
    ) async throws -> (sample: String?, outcome: SearchToolsTool.SampleOutcome, calls: [ScriptedModelCall]) {
        let model = ScriptedLanguageModel(replies)
        let outcome = try await SampleSnippet.generate(
            forTask: "the current temperature where the trip goes",
            over: try entries(),
            using: config(over: model)
        )
        return (outcome.snippet, outcome, model.calls)
    }

    // MARK: - The accepting path

    @Test("a snippet that clears every gate is returned as written, on the first turn")
    func validatedSampleIsReturnedOnTheFirstTurn() async throws {
        let (sample, _, calls) = try await Self.generate(replies: [Self.goodSnippet])

        #expect(calls.count == 1)
        #expect(sample?.contains("await tools.getCities({})") == true)
        #expect(sample?.contains("```") == false)
        #expect(calls[0].prompt?.contains("the current temperature where the trip goes") == true)
    }

    @Test("the generation session is opened with the matched signature blocks and the one-fenced-block envelope")
    func instructionsCarryTheMatchedBlocksAndTheEnvelope() async throws {
        let entries = try Self.entries()
        let model = ScriptedLanguageModel([Self.goodSnippet])

        _ = try await SampleSnippet.generate(forTask: "a temperature", over: entries, using: Self.config(over: model))

        let opened = try #require(model.calls.first?.instructions)
        for entry in entries {
            #expect(opened.contains(entry.block))
        }
        #expect(opened.contains("one fenced code block"))
        #expect(opened.contains("tools.*"))
        // The JavaScript licence is explicit: the functions fetch data, the code
        // around them does the work. An earlier draft said "Call only the tools.*
        // paths listed above", which reads as restricting the snippet to tool calls
        // rather than restricting which paths are callable.
        #expect(opened.contains("Write whatever JavaScript the task needs"))
        #expect(opened.contains("The functions fetch data"))
        #expect(!opened.contains("Call only the tools.* paths listed above"))
        // Each rule carries its mechanical consequence, which is what the dry run
        // actually enforces.
        #expect(opened.contains("comes back as an error, not as data"))
        #expect(opened.contains("without it you hold a promise, not a value"))
        #expect(opened.contains("reading any other field is an error")
            || opened.contains("reading any other field \\\n        is an error"))
    }

    // MARK: - The four failure kinds, each fed back into the same session

    @Test("a reply with no fenced code block feeds back a fence demand and retries in the same session")
    func missingFenceFeedsBackAndRetries() async throws {
        let (sample, _, calls) = try await Self.generate(
            replies: ["Sure! I will call getCities and then getTemperature.", Self.goodSnippet]
        )

        #expect(calls.count == 2)
        #expect(calls[1].prompt?.contains("no fenced code block") == true)
        // The repair turn goes to the same session: its transcript holds the
        // opening prompt before the feedback.
        #expect(calls[1].prompts.count == 2)
        #expect(calls[1].prompts.first == calls[0].prompt)
        #expect(sample?.contains("await tools.getTemperature") == true)
    }

    @Test("a snippet that does not parse feeds back the engine's own message and retries")
    func syntaxErrorFeedsBackTheEngineMessage() async throws {
        let (sample, _, calls) = try await Self.generate(
            replies: ["```js\nconst x = await tools.getCities({});\nreturn x +;\n```", Self.goodSnippet]
        )

        #expect(calls.count == 2)
        let feedback = try #require(calls[1].prompt)
        #expect(feedback.contains("does not parse"))
        // The engine's message, not a paraphrase of it.
        #expect(feedback.contains("Unexpected token"))
        #expect(sample?.contains("await tools.getTemperature") == true)
    }

    @Test("a snippet naming an invented path feeds back the paths that do exist and retries")
    func unknownPathFeedsBackTheRealPaths() async throws {
        let (sample, _, calls) = try await Self.generate(
            replies: ["```js\nreturn await tools.getItinerary({});\n```", Self.goodSnippet]
        )

        #expect(calls.count == 2)
        let feedback = try #require(calls[1].prompt)
        #expect(feedback.contains("tools.getItinerary"))
        #expect(feedback.contains(UnknownToolHint.missingPathPhrase))
        #expect(feedback.contains("tools.getCities"))
        #expect(feedback.contains("tools.getTemperature"))
        #expect(sample != nil)
    }

    @Test("a snippet naming a real catalog path outside the matched set is rejected too")
    func pathOutsideTheMatchedSetIsRejected() async throws {
        // `getTemperature` exists in the catalog but is not one of the matched
        // entries handed to the gate, so the sample may not name it.
        let matched = try #require(try Self.entries().first { $0.path == "getCities" })
        // One rejected reply for each attempt: an exhausted script throws, and
        // a session error now propagates instead of yielding `nil`.
        let model = ScriptedLanguageModel(Self.everyAttempt(
            "```js\nreturn await tools.getTemperature({ city: \"PDX\" });\n```"))

        let outcome = try await SampleSnippet.generate(
            forTask: "a temperature", over: [matched], using: Self.config(over: model))

        #expect(outcome.snippet == nil)
        let feedback = try #require(model.calls.last?.prompt)
        #expect(feedback.contains("tools.getTemperature"))
        #expect(feedback.contains("tools.getCities"))
    }

    @Test("a snippet that throws against the typed mocks feeds back the thrown message and retries")
    func dryRunFailureFeedsBackTheThrownMessage() async throws {
        let (sample, _, calls) = try await Self.generate(
            replies: ["```js\nconst trip = await tools.getCities({});\nreturn trip.itinerary;\n```", Self.goodSnippet]
        )

        #expect(calls.count == 2)
        let feedback = try #require(calls[1].prompt)
        #expect(feedback.contains("declared signatures"))
        #expect(feedback.contains("itinerary"))
        #expect(feedback.contains("{ cities: string[] }"))
        #expect(sample?.contains("await tools.getTemperature") == true)
    }

    /// The envelope that closes each turn of feedback, as the generator reads it.
    static let envelope =
        "Reply with one fenced code block containing only the snippet, and nothing else — "
        + "no prose, no explanation, no second block."

    @Test("the feedback of a reply with no fence is exactly the fence demand and the envelope")
    func theFeedbackOfNoFenceIsExact() async throws {
        let (_, _, calls) = try await Self.generate(replies: ["no fence at all", Self.goodSnippet])

        #expect(calls[1].prompt == "Your reply had no fenced code block. \(Self.envelope)")
    }

    @Test("the feedback of a snippet that does not parse is exactly the engine message, the fix and the envelope")
    func theFeedbackOfASyntaxErrorIsExact() async throws {
        let snippet = "return x +;"
        let (_, _, calls) = try await Self.generate(replies: ["```js\n\(snippet)\n```", Self.goodSnippet])

        let reported = try #require(Self.syntaxError(of: snippet))
        #expect(
            calls[1].prompt
                == "That snippet does not parse. JavaScript reported: \(reported) Fix it. \(Self.envelope)")
    }

    /// The message of the syntax check of `snippet`, as the engine gives it.
    ///
    /// - Parameter snippet: the snippet to check.
    /// - Returns: the description of the error, or `nil` when it parses.
    static func syntaxError(of snippet: String) -> String? {
        do {
            try JSCInterpreter().checkSyntax(of: snippet)
            return nil
        } catch {
            return (error as? InterpreterError)?.description ?? String(describing: error)
        }
    }

    @Test("the feedback of an invented path is exactly the path, the real paths and the envelope")
    func theFeedbackOfAnInventedPathIsExact() async throws {
        let (_, _, calls) = try await Self.generate(
            replies: ["```js\nreturn await tools.getItinerary({});\n```", Self.goodSnippet])

        #expect(
            calls[1].prompt
                == "That snippet calls tools.getItinerary, which \(UnknownToolHint.missingPathPhrase). "
                + "These are the only paths that exist: tools.getCities, tools.getTemperature. "
                + "Rewrite it using those. \(Self.envelope)")
    }

    @Test("the feedback of a failed dry run is exactly the thrown message, the fix and the envelope")
    func theFeedbackOfADryRunFailureIsExact() async throws {
        let snippet = "const trip = await tools.getCities({});\nreturn trip.itinerary;"
        let (_, _, calls) = try await Self.generate(replies: ["```js\n\(snippet)\n```", Self.goodSnippet])

        let thrown = try #require(
            await TypedMockDryRun.apiUsageFailure(in: snippet, against: try Self.entries(), using: JSCInterpreter()))
        #expect(
            calls[1].prompt
                == "That snippet failed when its calls were checked against the declared signatures: \(thrown) "
                + "Fix it. \(Self.envelope)")
    }

    @Test("the four feedback messages are distinct, so each failure kind is legible on its own")
    func theFourFeedbackMessagesAreDistinct() async throws {
        let failing = [
            "no fence at all",
            "```js\nreturn x +;\n```",
            "```js\nreturn await tools.getItinerary({});\n```",
            "```js\nconst trip = await tools.getCities({});\nreturn trip.itinerary;\n```",
        ]
        var leads: Set<String> = []
        for reply in failing {
            let (_, _, calls) = try await Self.generate(replies: Self.everyAttempt(reply))
            let feedback = try #require(calls.last?.prompt)
            leads.insert(String(feedback.prefix(while: { $0 != "." })))
        }
        #expect(leads.count == 4)
    }

    // MARK: - Never blocking discovery

    /// The replies past the attempt limit that the script of
    /// ``alwaysFailingGeneratorGivesUpAtTheAttemptLimit()`` holds, so a loop
    /// that does not stop at the limit would get them.
    static let repliesPastTheLimit = 2

    @Test("an always-failing generator gives up at the attempt limit instead of looping")
    func alwaysFailingGeneratorGivesUpAtTheAttemptLimit() async throws {
        let noFence = "I cannot write that."
        let replies = Array(
            repeating: noFence, count: Self.attemptLimit + Self.repliesPastTheLimit)
        let (sample, _, calls) = try await Self.generate(replies: replies)

        #expect(sample == nil)
        #expect(calls.count == Self.attemptLimit)
    }

    @Test("running out of attempts gives a note with the count of attempts and the last failure")
    func runningOutOfAttemptsGivesTheNote() async throws {
        let attempts = Self.attemptLimit
        let (_, outcome, _) = try await Self.generate(replies: Self.everyAttempt("I cannot write that."))

        let note = SampleSnippet.exhaustedNote(attempts: attempts, lastFailure: SampleSnippet.missingFenceFailure)
        #expect(outcome == .failed(note: note))
    }

    @Test("the note of the attempts names the count and the failure")
    func theNoteOfTheAttemptsNamesTheCountAndTheFailure() {
        let attempts = Self.attemptLimit
        let note = SampleSnippet.exhaustedNote(attempts: attempts, lastFailure: "the failure text")

        #expect(note.contains("no sample passed the check in \(attempts) attempts; the last failure: the failure text"))
    }

    @Test("the note of one attempt names the attempt in the singular")
    func theNoteOfOneAttemptIsSingular() {
        let note = SampleSnippet.exhaustedNote(attempts: CountedNoun.singularCount, lastFailure: "the failure text")

        #expect(note.contains("no sample passed the check in 1 attempt; the last failure: the failure text"))
    }

    @Test("a generator that throws propagates its error, so the caller can show it")
    func throwingGeneratorPropagatesItsError() async throws {
        // An empty script throws on the very first turn.
        await #expect(throws: ScriptedLanguageModelError.unscripted(answerCount: 0)) {
            try await Self.generate(replies: [])
        }
    }

    @Test("a generator whose session fails propagates that error")
    func failedGeneratorPropagatesItsError() async throws {
        let failure = ScriptedSessionFailure(model: "stub/standard")
        let model = ScriptedLanguageModel(answers: [.failure(failure)])

        await #expect(throws: failure) {
            try await SampleSnippet.generate(
                forTask: "a temperature", over: try Self.entries(), using: Self.config(over: model))
        }
    }

    @Test("no matched entries means no sample, and the model gets no call at all")
    func noMatchedEntriesPromptsNoModel() async throws {
        let model = ScriptedLanguageModel([Self.goodSnippet])

        let outcome = try await SampleSnippet.generate(forTask: "anything", over: [], using: Self.config(over: model))

        #expect(outcome == .absent)
        #expect(model.calls.isEmpty)
    }
}

/// The snippet of an outcome, read the one way each test above reads it.
extension SearchToolsTool.SampleOutcome {
    /// The snippet of a ``snippet(_:)`` outcome, and `nil` for each other
    /// outcome.
    fileprivate var snippet: String? {
        if case .snippet(let snippet) = self { snippet } else { nil }
    }
}
