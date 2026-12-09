import Foundation
import FoundationModels
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the in-band notice a `runCode` snippet gets back when it called
/// `tools.*` and returned a value carrying nothing those calls returned (task
/// `wnfzwxg`).
///
/// Driven end to end through `MultiTool.call`, because the notice is a fact
/// about a whole run — which `tools.*` calls it made, and what it handed
/// back — and a test that poked the ledger directly would prove the arithmetic
/// while proving that no snippet reaches it. The cases of many values are
/// graded on the ledger itself, at the end.
///
/// The notice text is read from ``ToolReturnLedger/uncarriedReturnNotice``
/// rather than restated here, for ``RepairDirective/closingLine``'s reason: a
/// copy in a test would go on satisfying `!output.contains(_:)` after a reword,
/// holding whether or not anything was said.
@Suite("ToolReturnLedger")
struct ToolReturnLedgerTests {
    /// Runs one snippet against a `getIssueCount` binding and hands back the
    /// text the model would read.
    ///
    /// `IssueCountTool` is the fixture throughout: it takes an argument, so a
    /// call cannot be written by accident, and it answers one scalar, so what
    /// the run recorded is a set of exactly one value.
    ///
    /// - Parameter code: the snippet to run.
    /// - Returns: the rendered `runCode` output.
    /// - Throws: whatever `MultiTool.call(arguments:)` throws.
    private static func run(_ code: String) async throws -> String {
        let registry = try MultiTool.Builder(mode: .open).addTool(IssueCountTool()).buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    // MARK: - Every snippet whose result carries none of what it read

    @Test("a snippet that fires a tool, discards its return and answers in prose is told what it produced")
    func aSnippetThatNarratesIsToldItCarriedNothing() async throws {
        // The recorded failure, in miniature: the call happens, the value is
        // thrown away, and a sentence about the value goes back in its place.
        // Nothing about the shape of that snippet is wrong — it returns a
        // string, which is a successful snippet — so the whole of what
        // separates it from a real answer is what this notice says.
        let output = try await Self.run("""
            await tools.getIssueCount({ repo: 'demo' });
            return "I have started the issue count and will report it shortly.";
            """)

        #expect(output.contains(ToolReturnLedger.uncarriedReturnNotice))
    }

    @Test("a snippet that fires a tool and answers with a status flag is told what it produced")
    func aSnippetThatAnswersWithAStatusFlagIsToldItCarriedNothing() async throws {
        // The shape three real-model runs actually produced (task `wnfzwxg`): the
        // call happens, the value is thrown away, and a hand-written status
        // object goes back in its place. It holds no sentence at all, which is
        // why the first rule — which asked for a string leaf before it would
        // report — stayed silent on the one shape the model writes.
        let output = try await Self.run("""
            await tools.getIssueCount({ repo: 'demo' });
            return { started: true };
            """)

        #expect(output.hasSuffix(ToolReturnLedger.uncarriedReturnNotice))
    }

    @Test("the notice is the last thing the model reads, after the value and after any console output")
    func theNoticeClosesTheOutput() async throws {
        // Same placement as `RepairDirective.closingLine`: the action to take
        // next is the last line, so it is not buried above a console section
        // the model reads afterwards.
        let output = try await Self.run("""
            console.log('looked the repository up');
            await tools.getIssueCount({ repo: 'demo' });
            return "I will send the count along soon.";
            """)

        #expect(output.hasSuffix(ToolReturnLedger.uncarriedReturnNotice))
        #expect(output.contains("looked the repository up"))
    }

    @Test("a snippet that fires a tool and returns nothing at all is told what it produced")
    func aSnippetThatReturnedNothingIsToldItCarriedNothing() async throws {
        // The limit case of the same fact, and the least arguable one: a value
        // that holds no scalar holds none of what the call returned.
        let output = try await Self.run("await tools.getIssueCount({ repo: 'demo' });")

        #expect(output.hasSuffix(ToolReturnLedger.uncarriedReturnNotice))
    }

    @Test("a snippet that computed its answer out of what it read is told the same fact, and asked to check it")
    func aComputedValueIsToldTheSameFact() async throws {
        // Doubling the count carries no text from the call, so the fact the
        // notice states holds here word for word. Nothing structural separates
        // this value from `return { started: true }` above — both share nothing
        // with what the call returned, and only intent tells them apart, which
        // the ledger cannot see. So the notice fires, and the conditional in
        // its action clause is what a snippet that computed deliberately reads
        // and moves past.
        //
        // The first rule bought silence here, and paid for it by staying silent
        // on the failing shape as well: three real-model runs, one pass (task
        // `wnfzwxg`). This is that trade taken the other way, and this test is
        // where it is recorded.
        let output = try await Self.run("return (await tools.getIssueCount({ repo: 'demo' })).count * 2;")

        #expect(output == "84\n\n\(ToolReturnLedger.uncarriedReturnNotice)")
    }

    // MARK: - Every snippet that carried the value is left alone

    @Test("a snippet that returns the value its tool call gave it gets the value alone")
    func aSnippetThatReportsGetsNoNotice() async throws {
        // The passing shape. A notice here would be a false claim, and would
        // send a model that answered correctly back around for another answer.
        let output = try await Self.run("return (await tools.getIssueCount({ repo: 'demo' })).count;")

        #expect(output == "42")
    }

    @Test("a sentence built around the value a tool returned carries it, and gets the value alone")
    func aSentenceCarryingTheValueGetsNoNotice() async throws {
        // A returned string is not the defect; a returned string carrying
        // nothing is. This snippet formats the value it read into prose, which
        // still delivers it.
        let output = try await Self.run("""
            const issues = (await tools.getIssueCount({ repo: 'demo' })).count;
            return "Open issues: " + issues;
            """)

        #expect(output == "\"Open issues: 42\"")
    }

    @Test("a snippet that called no tool at all gets the value alone, whatever it returned")
    func aSnippetThatCalledNothingGetsNoNotice() async throws {
        // With no call recorded there is no value the snippet could have
        // carried, so there is nothing to say. `runCode` is a calculator as
        // well as a tool surface, and a plain computation must stay silent.
        let output = try await Self.run("return \"nothing was called here\";")

        #expect(output == "\"nothing was called here\"")
    }

    // MARK: - Many values

    /// The first of ``manyValues``. Each value has four digits, thus no value
    /// is inside another one.
    private static let firstManyValue = 1000

    /// The most values that the ledger compared before, on either side.
    private static let formerRecordedValueBound = 512

    /// The last of ``manyValues``: one past the values that bounded the
    /// ledger before.
    private static let lastManyValue = firstManyValue + formerRecordedValueBound

    /// The values of the tests of many values, more than the ledger held
    /// before.
    private static let manyValues = (firstManyValue...lastManyValue).map { InterpreterValue.number(Double($0)) }

    @Test("a run that recorded more values than the old bound still gets the notice when its answer carries none")
    func manyRecordedValuesStillJudge() async throws {
        let ledger = ToolReturnLedger()
        ledger.record(.array(Self.manyValues))

        #expect(ledger.notice(forReturnValue: .string("a sentence carrying none of that")) != nil)
    }

    /// The control of ``manyRecordedValuesStillJudge()``: it pins the
    /// containment search over many values. The old ledger also gave no
    /// notice here, because it judged nothing past its bound.
    @Test("a run that recorded more values than the old bound gets no notice when its answer carries the last")
    func manyRecordedValuesFindTheCarriedOne() async throws {
        let ledger = ToolReturnLedger()
        ledger.record(.array(Self.manyValues))

        #expect(ledger.notice(forReturnValue: .string("the count is \(Self.lastManyValue) today")) == nil)
    }

    @Test("an answer of more values than the old bound gets the notice when it carries none of the recorded value")
    func manyReturnedValuesStillJudge() async throws {
        let ledger = ToolReturnLedger()
        ledger.record(.string("the recorded text"))

        #expect(ledger.notice(forReturnValue: .array(Self.manyValues)) != nil)
    }

    /// The control of ``manyReturnedValuesStillJudge()``: it pins the
    /// containment search over many values. The old ledger also gave no
    /// notice here, because it judged nothing past its bound.
    @Test("an answer of more values than the old bound gets no notice when its last is inside the recorded value")
    func manyReturnedValuesFindTheCarriedOne() async throws {
        let ledger = ToolReturnLedger()
        ledger.record(.string("there were \(Self.lastManyValue) issues"))

        #expect(ledger.notice(forReturnValue: .array(Self.manyValues)) == nil)
    }

    // MARK: - Large values and Unicode forms

    /// The length of each large value: far longer than a short answer.
    private static let largeValueLength = 100_000

    /// It passes on the old ledger too, which held one value under its
    /// bound. It pins the answer of the length filter of the automaton:
    /// the filter leaves out a pattern that cannot fit, and the notice stays.
    @Test("a large recorded value beside a short answer that carries none of it gets the notice")
    func aLargeRecordedValueBesideAShortAnswerGetsTheNotice() async throws {
        let ledger = ToolReturnLedger()
        ledger.record(.string(String(repeating: "x", count: Self.largeValueLength)))

        #expect(ledger.notice(forReturnValue: .string("done")) != nil)
    }

    @Test("the automaton of a short answer holds no pattern that is longer than the answer")
    func aPatternLongerThanEachTextIsLeftOut() {
        let long = String(repeating: "x", count: Self.largeValueLength)

        #expect(PatternSet.patterns([long, "do"], thatFitIn: ["done"]) == ["do"])
    }

    /// Each side is large and they share no text: each automaton holds the
    /// whole of its side, and the notice still comes.
    @Test("a large recorded value beside a large answer that shares no text gets the notice")
    func twoLargeValuesThatShareNoTextGetTheNotice() async throws {
        let ledger = ToolReturnLedger()
        ledger.record(.string(String(repeating: "x", count: Self.largeValueLength)))

        #expect(ledger.notice(forReturnValue: .string(String(repeating: "y", count: Self.largeValueLength))) != nil)
    }

    /// It passes on the old ledger too: `String.contains` compared by
    /// canonical equivalence. It pins the NFC form of the values, which the
    /// byte automaton needs.
    @Test("an answer that has a recorded value in another Unicode normal form carries it")
    func anotherNormalFormOfTheValueIsCarried() async throws {
        let ledger = ToolReturnLedger()
        ledger.record(.string("cafe\u{301}"))

        #expect(ledger.notice(forReturnValue: .string("the order: caf\u{E9} au lait")) == nil)
    }
}
